# Plan: War Within Us

An original 3D real-time strategy game in Godot 4, built on the
[learnings](target/learnings/README.md).

Status: **milestone A, first playable, is built and awaits the owner's
phone.** See [Where the build stands](#where-the-build-stands).

## Where the build stands

| Piece | State |
|---|---|
| 0.2 skeleton, tests, APK | Built. APK builds; the phone install is still unconfirmed. |
| 1.1 to 1.8 simulation core | Built and tested headless. |
| 1.9 deploy and crushing | Built: rocket artillery must stand still to deploy before it fires and packs up before it moves; tanks run over enemy infantry. |
| 1.10 fog of war | Built, with line of sight (see rulings below). |
| 1.11 research | Built: 24 items in five chains, text generated from the numbers. |
| 1.13 opponent | Built to the owner's proposal below. |
| Walls, Watchtower | Built. Walls are drawn as a line, join up into one run, block every other team's sight, and leave a breach when destroyed. |
| 2.1 to 2.6 presentation | Second pass built: photographed ground materials, depth-shaded water, straight road bridge, foliage, camouflage and grime on every model, jointed infantry, lit smoke. Desktop renderer adds volumetric fog and smoke, ambient occlusion and bounced light. |
| 2.7 audio | Third pass: 149 pre-rendered synthesised sounds (near and distant takes, several variations each), panned, compressed and limited in game. After the owner heard "a drum or a can", the outdoor reverb lost its dense early reflections and ground comb, pitched "thump" sweeps were replaced by unpitched weight, and the tails were cut. No recordings are used yet. Codex review rounds (by analysis of renders, plots and code; not listening): score 7, 7.5, 7.8, then **8.0 pass** (round 6); weapons 6, 7, 7.5, 7.8 (round 6), round 7 added material (explosions carry the struck material: steel or masonry versions of the shell and rocket bursts, with close and far takes) and was not reviewed; the owner accepted weapons at 7.8 (2026-11-29). Open: sample-accurate fades when a voice is taken, and listening on the phone. |
| 3.1 to 3.5 touch and HUD | Second pass built: plate-style interface, clock-wipe progress, control groups, per-building queues, zoom 50% to 200%, MOVE and ATTACK commands, fine selection rings, corner brackets on a selected building, slim ticked health bars, ground outlines for build area and reach. Checked with scripted touches on a desktop only. |
| 1.12 mission script, save / load, campaigns | Built (see the rulings of 2026-11-29). |
| Second model kit | Not built. |
| Milestone B fun pass | Started with the owner's first playtest. No number has yet been tuned by play. |

Performance on the owner's phone (Samsung Galaxy A55, Xclipse 530; target
about 45 fps, 30 at worst):

| Scene | Before | After |
|---|---|---|
| Start of a match | 21 to 28 fps | 56 to 59 fps |
| Menu backdrop over the ruined town (heaviest scenery) | not measured | 32 to 40 fps |

What did it: scenery (trees, bushes, rocks, ruins, grass) is drawn in
16 x 16-cell tiles instead of one batch per kind across the whole map, so
only what is near the camera is drawn (2.3 million triangles a frame down
to about 0.4 million on the phone, 9.7 million to 1.5 million on a PC);
the phone draws the world at 67% of its resolution and sharpens it back up
with FSR 1 (the interface stays at full resolution); no 2x MSAA on the
phone (FXAA only), cheaper soft shadows, shadows out to 45 units, low
props cast no shadow there, and a 60 fps cap. Gameplay is untouched. Debug
builds print a PERF line every three seconds; `tools/phone_perf.sh` starts
a match on a connected phone and prints them, and `-- --play --probe`
lists where the triangles are.

Second pass (2026-11-29, owner: "my phone gets hot ... 30 fps is mostly
fine with good quality"). The phone's own log from a play session showed
about 38 fps at 26 ms a frame with the 60 fps cap never reached: the
graphics chip ran flat out the whole time, and the skin read 39.9 C. What
changed, none of it visible:

- Phones run at **30 fps** by default (`Stage.apply_frame_cap`); Settings >
  Device > Smooth 60 fps turns 60 back on.
- The ground shader no longer reads each layer's 1 x 1 mip per pixel per
  frame; the averages are worked out once at load (`layer_avg`).
- The interface: income, power, unit limit and every build tile's lock,
  limit and count walked all buildings (walls included) about 30 times a
  frame; now once per world step (10 a second). Command tiles, tabs and icon
  buttons redraw only when what they show changes; pills only while lit.
- The 3D view walks only the unit and building slots in use (not all 920
  every frame), and wall sections look at their neighbours every fifth frame.

Measured on a PC with the phone renderer at the phone's resolution
(`-- --play --bench`, `game/boot/bench.gd`): in a 24-unit fight shadows are
314k of 577k triangles drawn, scenery props 281k; a shorter shadow reach
(45 to 32) saves 2%, a single shadow layer 7%, so shadows were left as they
are. The bench also runs on a phone: a debug build reads switches once
from `files/dev_args.txt` (`adb shell run-as com.warwithinus.game sh -c
"echo --play --bench > files/dev_args.txt"`, then start the game). It prints
BENCH lines with graphics time per scene and with shadows, glow, props,
ground, interface and resolution each switched off in turn. It has not yet
been run on the phone (the phone was locked); that run decides any further
cut.

Known shortfalls, said out loud:

- Played on one phone (Galaxy A55) only; touch feel and haptics have the
  owner's word but no wider testing. The phone renderer has no volumetric fog; it
  cannot have, so the phone shows particle smoke only.
- Models are built in code. They now carry camouflage, grime and shading,
  and infantry have knees and rifles, but they are not sculpted characters.
  Reaching the look of a big-budget game needs authored models (glTF)
  dropped in through `ModelKit`. That is the next step for looks.
- The simulation step peaks near 30 ms on a desktop in the largest
  fights on the 96 x 96 map. That needs measuring on a phone.
- Two equal computer opponents still often fail to finish each other
  inside 30 minutes.

## Rulings from the first playtest

Decided by the owner on 2026-11-28. Where these differ from the tables
further down, these win.

| Ruling | State |
|---|---|
| "if command center is destroyed game should be over"; the goal is "to defeat the central high command" | Built. A side lives while its High Command stands. |
| "area of build cannot be too far from command center" | Built. Buildings go within 12 cells of the High Command, not of any building. |
| Sub-commands the player can build: "only keep in plan rn, lets keep it shelved for now" | Reversed by the owner later the same day; see the third playtest. |
| Enemy has "multiple small bases around the large base, tier wise defense" | Built on the Black Soil map: an outer line at the three crossings, a ring of small bases, guns around the High Command. |
| "maps should be larger" | Built: 96 x 96, was 64 x 64. |
| "some vehicles are super fast" | Slowed: scout 3 ticks per cell, fighting vehicle 4, tank 5, artillery 6, infantry 7 to 8. |
| Enemy "targetting walls, though that wall blocks nothing"; walls give no area view | Built. Nothing picks a wall as a target unless it bars the way to where the unit is going. A wall sees only its own cell. |
| Recon must not run into the enemy and flee "without firing a single bullet" | Built. Every unit shoots back while moving. Recon engages what it can beat and withdraws from what it cannot. |
| "there should be a way to identify last stand" | Built. A group that should pull back but cannot outrun what is chasing it turns and fights. |
| "baracks have shared production queue" | Read as: a selected barracks should show and control only its own queue. Built that way; the INFANTRY and VEHICLES tabs still spread work across all of them. To be confirmed with the owner. |
| "trees, large rocks, hills block vision and only gives a small aoe vision behind them, enabling ambush mechanics" | Built as line of sight: one or two cells into cover, the rim of a hill from below; from high ground you see over cover on low ground. |
| "a tower's vision is not blocked by them", "tower has higher vision aoe" | Built: Watchtower, sight 12, ignores line of sight. |
| Zoom "max level cap of 50% to 200%" | Built. |
| Interface "like a aaa game not like a web browser buttons" | Second pass built. |
| "super improve the graphics", "real volumetric fogs and smoke", "high quality characters" | Second pass built, with the shortfall on characters stated above. |

## Rulings from the second playtest

Decided by the owner on 2026-11-28, after playing the second pass.

| Ruling | State |
|---|---|
| "we are ourselves unable to pull units when in conflict, it is overriding human commands" | Fixed. A tap or right-click is now a plain move: units go where they are told and only shoot back on the way. ASSAULT (stop and fight on the way) is the opt-in mode. A test pulls a tank out of a duel. |
| "each baracks should have its own queue", "independent queue of 20" | Built. Every barracks and vehicle works has its own queue of 20. The INFANTRY and VEHICLES tabs act on one named building (shown as #1, #2...; tap to step to the next). Nothing is spread across buildings any more. |
| "dont' make 1 unit as pack of 4, make it individual" | Built. Rifleman, Rocket Soldier and Marksman are single soldiers. Unit limit raised to 100 per side. |
| "reduce the cost" | Rifleman 22, Rocket Soldier 40, Marksman 50, Scout Car 110, Fighting Vehicle 210, Battle Tank 340, Rocket Artillery 380. Read as unit prices; buildings unchanged. |
| "the minimap rendered section must be a rect not a trapezium" | Built. |
| "the selection control should also be better" | With a mouse: drag a box, click to select, Shift adds, double-click takes all of a class on screen, click empty ground to clear, right-click to order, middle-drag or WASD to look. With touch: a BOX button arms a one-finger selection box, tapping your own building always selects it, three control groups. |
| "clicking on building shows its aoe" | Built: dotted outlines for weapon reach (red), sight (white), repair reach (green) and the High Command's build area (blue). Shown while placing a building as well. |
| "a bunker can attack its full aoe even through forest when tower or other unit provides vision" | Confirmed by a test: alone it cannot see through the wood, with a tower spotting it fires. |
| Last stand: "understand basis of avg damage per socond arround it whether it can survive running back based on how deep its in the range and time to come out" | Built. For each unit: damage per tick from every enemy that can reach it, times the ticks it stays in reach (until it walks out of a gun's range; the whole way home if the enemy is as fast). It runs if at least half the group by value would live. |
| "later waves are also smarter using high range enemies first and attacking slowing from distance, and damaging bunkers" | Built as a siege: artillery shells the nearest known gun from beyond its reach while the rest hold out of range; the assault goes in when the guns are down. The opponent now saves for artillery once it has found guns. |
| "priortizing a structure or unit which can attack back" | Built into target choice for every unit: armed things first, walls never. |
| Intelligence: knows "only what they have seen"; units, tech, vehicles, buildings; "a separate menu to see how much info we have gathered"; "facts gathered along with confidence, confidence reduces with time" | Built, the same for both sides (`game/sim/intel.gd`). See below. |
| "maps should not be simple", "learn from the original game on how to design maps" | Rebuilt. Taken from the study notes as principles, not layouts: several attack routes each with its own price, dense defended lines, power as the weak point, more than one enemy base. |
| "unreal like quality", "improve each buildings", "improve lighting", ground | In progress; see the shortfalls above. |

### Intelligence

Each team keeps a picture of the enemy made only of what its own units
and buildings have seen.

| Fact | How it is learned | How it ages |
|---|---|---|
| Enemy units, by class | Seeing the unit | Confidence 100% when seen, falling to 0 over 3 minutes, then dropped. Removed at once if seen to die. |
| Enemy buildings, by type | Seeing the building | 100% when seen, falling over 10 minutes to a floor of 30%. Removed when its site is seen empty. |
| Infantry upgrades | Seeing their infantry up close | The research is known for good; how current the picture is falls to 0 over 8 minutes. |
| Vehicle upgrades | Seeing their vehicles up close | Same |
| Defence upgrades | Seeing a bunker or gun | Same |
| Building upgrades | Seeing any finished building | Same |
| Economy and logistics research | Only a close look at their Research Lab, which also reveals everything else | Same |

The INTEL button opens the list with a confidence bar per line. The
opponent reads the same kind of picture to choose research and units: it
logs lines such as "research: Composite Plating (enemy fields mostly
vehicles)" and "Body Armour (enemy infantry shoot further and harder)".

### Map rules (for every map)

- **The player starts at the bottom and climbs upward; the enemy is at the
  top.** The bottom of the screen carries the controls (minimap, command
  card), so the fighting must happen up-screen where nothing covers it.
  Owner's ruling, 2026-11-28: "keep it in mind for next map". Black Soil
  was drawn the other way and is turned a quarter turn
  (`MapData.turn_left()`) to follow it; new maps are drawn this way from
  the start.

### The battlefield

"Black Soil", 96 x 96, mirrored through its centre. A river divides it.

| Route | Price |
|---|---|
| Road bridge in the middle | Fastest. A wall line, two bunkers and an anti-tank gun. |
| Two narrow bridges | Slower lanes through woods that hide whoever waits. A bunker and a wall line each. |
| Two fords on the far flanks | Slowest; wading. A bunker and a wall line each. |

Walled hills overlook the approaches: rock rims with two ramps each, a
gun and a Watchtower on the enemy's three. Lakes and marsh close the gaps
between routes. Behind the line are three small bases (one with a
barracks, one with a vehicle works, each with a power plant: cut the
power and guns go dark), then the High Command with its own guns.
`game/tools/map_check.gd` prints the map and checks every route.

## Rulings from the third playtest

Decided by the owner on 2026-11-28.

| Ruling | State |
|---|---|
| "the original game had allowed multiple command centers, to expand the build area and the max capacity of troops, we should also add such mechanics" | Built as the Command Post (450, 2 x 2). Building is allowed within 9 cells of each post; a new post may go up to 22 cells from the High Command or another post, so posts can leapfrog forward. Each post adds 25 to the unit limit (60 with the High Command alone, 140 at most). Losing a post loses its area and its share of the limit, never the battle. The opponent builds posts when its army reaches its limit, and its barracks and vehicle bases on the map each carry one. |
| "research building should not have any queue" | Built. A lab works on one project at a time; a second is refused with a reason. |
| "destroying gives more money than defending" | Built. A kill within 18 cells of your own High Command pays 10% of the victim's price, anywhere else 25%; a destroyed building pays 40%. Walls pay nothing. |
| "economy also depends of level" | Built. Three levels, hardest last: Recruit: you earn 120% and start with 900, it earns 80%. Normal: both 100%, you start with 600. Veteran: you earn 90% and start with 500, it earns 120%. Shown on the setup screen. |
| "check issues in movement of large group of troops, optimize it" | Built. A group of three or more of one kind now shares one flow field to its goal, worked out a little each tick, instead of each unit searching for its own path: everyone sets off at once and flows round each other. Near the goal each unit finishes with a short search of its own, capped so it stays cheap. Measured with `game/tools/group_bench.gd`: before, 60 units ordered across the map left 36 stuck short; now 58 to 60 arrive, and the simulation step stays under 5 ms. |
| "enemy's also find unconventional paths to attack, testing weakness & preparing waves to exploit them" | Built. Every attack is routed over a danger map: ground in reach of guns it knows of, and sectors where it has lost units, cost more. It takes a ford or a narrow bridge when the road bridge is held. Probes that die on one route raise the cost there for the next wave. |
| "walls should block vision similar to forests, friendly walls don't block vision but enemy walls do ... building walls safeguards from leaking some intel if done properly" | Built. A finished wall stops every other team's line of sight completely (the wall itself is seen, nothing past it); its owner looks straight through. A diagonal run also closes the corner gaps between its sections. From high ground you see over a wall on low ground, and a Watchtower sees over all walls. The opponent is bound by the same rule, so a closed wall line hides your base from its scouts. Breach a wall and you see through the hole. |
| "initially just 2 troops is not fair, one should atleast have 12, with a mix of different kinds" | Built. Every side starts with the same company of 12 (`Tables.START_ARMY`): five riflemen, three rocket soldiers, a marksman, a scout car, a fighting vehicle and a tank, formed up in front of its High Command. The opponent now holds back after losing scouts in a row instead of feeding a stronger army one unit at a time, and the edge it insists on before a main attack shrinks the longer it waits. |
| "single foot unit should take less space, packing closer, compared to vehicle ... don't make a pack of 4 again, i would still have individual addressability" | Built. A vehicle holds a whole cell. Up to four soldiers share a cell, each in its own place in a 2 x 2 block, never with a vehicle; every soldier is still its own unit, picked, ordered and killed on its own. A move order fills each destination cell with four soldiers or one vehicle, so thirty soldiers arrive as a tight block. A tank driving into a cell crushes the enemy soldiers in it; splash hits everyone in a cell. |
| "one can build over the wall, refunding half amount of wall and connecting the structure" | Built. Your own wall cells count as free ground for any other building; the sections under it go and half their price comes back, and the rest of the line joins onto the building. The placement bar says how many sections it replaces and the refund. |
| "building destroyed apart from walls and towers repair at 70% the rate" | Built as read: a building destroyed in battle (not a wall, a tower or the High Command) leaves a ruin for 2 minutes; tap the rubble and REBUILD it for 70% of its price, starting 30% along (so 70% of the time). |
| "buildings can be moved at 50% price" | Built. MOVE on a selected building picks a new site like placing one; it costs half, goes up half built at the new site, and its queue goes with it (the item under way is refunded and restarts). Not the High Command or walls. |
| "bridges are shining through the fog of war" | Fixed: bridges darken under fog like the ground. |
| "structures should look different in minimap, buildings shouldn't be dark blue, units are solid blue pixels, 1 px for foot unit and 4 px square for vehicles" | Built. Buildings are pale outlined blocks tinted toward their team; soldiers one solid pixel, vehicles a solid 4 x 4 square. |
| "selection should be, vehicles, infantry, all" | Built: ALL, INF, VEH beside the minimap (Ctrl+A, Ctrl+I, Ctrl+V on a PC). |
| "make 3 difficulties recruit, normal & then veteran, veteran being highest" | Built: Recruit, Normal (the default), Veteran. |
| "see if we need further improvements in control for touchscreen phones" | Built: the Android back button steps back instead of quitting; a quick two-finger tap does the same; pinch zooms toward the fingers; dragging a building, wall or box to a screen edge scrolls; the interface is 1.2 times larger on phones, and the small buttons beside the map were made about 7 mm tall. Still unfelt on a real phone. |
| "the hq looks partially buried in dirt, on one corner, need a terrain aware placement of buildings" | Built. Every building stands on a level pad that blends back into the slope round it, for buildings at the start and ones placed during play; only the ground pieces it touches are rebuilt (about 1 to 2 ms). |
| "first wave of enemy with vehicle is not launched untill the user builds their first building, stray foot soldier can come" | Built. Until the player has a finished building besides the High Command (walls do not count), the opponent sends only single foot scouts: no vehicles, no probes, raids or attacks. Its own defence is unaffected. |
| "new selection menu is looking ackward ... remove home, move idle selection somewhere else, if it doesnt fit remove it" | Built: one strip over the minimap (ALL, INF, VEH, then I, II, III, then BOX), no side rail; BASE and IDLE removed (H and . still work on a PC). "allow 2 attack" was not understood; the selection buttons now share the command buttons' look. |
| "diagnal lines on phone" | Fixed: shadow acne on the phone renderer; the ground no longer shadows itself there and the shadow offsets are larger. |
| "increase the brighness slightly" | Exposure 1.0 to 1.12. |
| "add a splashscreen, removing go-dot one" | Built: our own splash and app icon (`game/tools/brand_render.py` draws them). |
| "intel scrolling in phone is not working, in intel we should not focus on infantry at all, rather than tech" | Fixed scrolling (nothing in the list keeps a touch); the screen now leads with enemy technology, then structures, then vehicles; soldiers are no longer listed by kind. |
| "slow down fast vehicles" | Scout car 5 ticks a cell (was 3), fighting vehicle 6 (was 4), tank 6 (was 5), rocket artillery 7 (was 6); roads still take one off. |
| "tanks should be 1.4x foot speed, ifv 1.6, fastest vehicle should be not more than 2.2x" | Built. Speeds are tenths of a tick per cell and kept exact over a few cells: rifleman 7.0 (foot pace), tank 5.0 (1.4x), fighting vehicle 4.4 (1.6x), scout car 3.2 (2.2x, the fastest), rocket artillery 5.8 (1.2x). Roads speed everyone up by the same share, so the ratios hold everywhere. Tested. |
| "closely packed nav for selection on 2 sides of map was better, 3 options on each side, can be 4 on right side" | Built: ALL, INF, VEH on a rail left of the minimap; I, II, III, BOX on a rail right of it. |
| "how to play button is overlapping over play in phone, move it to right" | Moved to the bottom-right corner of the menu. |
| "if we design our map such that we always are at the bottom of map and slowly climb upwards ... rotate it 90 deg" | Built: Black Soil is turned so the player starts bottom left and the enemy is top right (a quarter turn anticlockwise; clockwise would have put the player top right). The opening camera looks from the base toward the middle. Now a map rule (above). |
| "instead of russia lets call USSR" | Done. |
| "skip codex review rn ... just put logs for it to review at once" | Done: `tools/review/changes.md` records what changed per area, and `bash tools/review.sh batch` reviews everything (pictures and sound) in one run when wanted. |
| "once done run a loop to show and ask codex for review on individual effects & items and run in loop till its all fixed" | Built as `tools/review.sh`: it renders every reviewed item (buildings, vehicles, soldiers, effects, ground, water, bridge, interface, phone renderer) and asks OpenAI Codex for a strict verdict on each, one item at a time, with a score out of 10 and concrete fixes. Pass needs 8 ("polished modern commercial"). The first full review passed 0 of 30 items, all scoring 4 or 5 ("competent indie"). Fix rounds are running per area; results go in the summary below when done. |

## Rulings of 2026-11-29: the campaign

| Ruling | State |
|---|---|
| "look at orignal game, bring levels, and story (by modernizing it)" | Built: nine levels in `data/campaign.gd`. Their shape follows the original's progression (a defence, a base assault, an infantry-only push, a strike with no base, an encirclement, a breakthrough, a final assault); the maps, story and characters are new, as this plan has always required. Story: the "Blackout" of winter 2031; Commander ANVIL against Col. Severin Kade, with Maj. Ortiz, Lt. Okafor, Sgt. Wren and Gen. Voss on the radio. Scripts in `data/campaign_scripts.gd`, run by `sim/mission.gd`. |
| Levels "close to the way it is there in game", enemy bases "designed to repel attacks", "its not dota... no lanes", "terrain should often guide players to find path" | Built in `sim/campaign_maps.gd`: valleys, ridges, rivers, lakes and plateaus give two or three approaches per base, each with its own price; bases sit behind chokepoints under overlapping bunkers and AT guns, walls channel attackers, towers watch from high ground, and each base has a power plant a flank can reach. Checked by `tools/campaign_map_check.gd`. |
| "story when it plays unlocks levels", "future levels are locked unless won", replay any time, "each level has a score and a time... time is considered a primary bechmark" | Built: `data/profile.gd` keeps best time, best score and stars per level (three stars at par, two within 1.5 x par). The end screen leads with the time, then stars, score and records, with NEXT MISSION. |
| Training: "you already have troops... movement, map and attack and gradually unit selection", then "a small zen map with small build of limited items and teaching building", skippable, "only teach basics" | Built as Training 1 and 2. Hints wait for the player's own actions (look around, select, ALL, move to a beacon, minimap, attack, INF/VEH, box, double tap; then power, barracks, training, bunker, hold a building), and a pulsing ring points at the control. Skippable from the campaign screen. |
| "lock some items or hide them in earlier levels" | Built: each level lists the buildings, units and research it offers; the rest is hidden, and tabs with nothing in them go away. The enemy obeys the same list. |
| "sort items as we are expected user to build" | Built: Power, Barracks, Bunker, Armour Factory, AT Gun, Lab, Tower, Wall, Command Post, read top row first. |
| "the name of building should not be vehicles" | Renamed Armour Factory (button "Factory"); its tab is ARMOUR. |
| "once research is done mark a check there", "improve the research items by looking at orignal game" | Built: 24 items on five pages (Infantry, Armour, Command, Defence, Economy), at most five a page, in chain order; done items keep their place with a tick. After the original: unlocks (Marksman School, Rocket Artillery), short chains behind a key item (Tuned Engines), and bigger effects (+2 armour, -30% reload, +50% bounty, x2 wall endurance, +3 build area). |
| "remove the repair building its too cumbursome" | Done: the Repair Depot is no longer built; Field Medics and Field Workshops heal units instead. |
| "long hold on a building gives option to move/destroy(sell)... short tap does what the functional part is", "walls can be destroyed by holding on it" | Built: a tap on the High Command opens BUILD, on a barracks INFANTRY, on a factory ARMOUR, on the lab RESEARCH. A long hold (or a right click with nothing selected) opens MOVE and SELL; on a wall DEMOLISH and WHOLE LINE. |
| "aut game save & resume" | Built: `sim/save_game.gd` saves the whole battle every 30 s and on pause, leaving or going to the background (about 45 KB, under 10 ms on a desktop). CONTINUE on the main menu resumes it. |
| "build a proper main menu", "custom fonts for game title", "git rid of how to play button", "ask codex for review" | Built: CONTINUE, CAMPAIGN, SKIRMISH, SETTINGS and a briefing per level; title in Saira Stencil One; HOW TO PLAY removed; reviewed by Codex in rounds. |
| "add a character avatar for each character talking to us", "more enhanced portait with actual face" | Built: `ui/portrait.gd` draws a lit face per speaker in a video-feed frame (own skin, eyes, hair, headgear, marks); the mouth moves while they speak. A painted `assets/portraits/<speaker>.png` replaces the drawing. |
| "add a loader... with a actual load percentage at splash screen", "call it initializing", "improve the font on splash screen & logo... super dope" | Built: `boot/loader.gd` loads every asset on worker threads and shows the real share done ("INITIALIZING ..."), then builds the battlefield. The splash and app icons were redrawn by `tools/brand_render.py`: stencil title, bevelled emblem in a rangefinder ring, map contours, a horizon glow. |

Not yet done: playing the campaign through on the phone, and tuning each
level's pace and difficulty by play. Every level has been built, placed,
run for its first minutes headless and seen in screenshots; none has been
played to its end by a person.

## Rulings of 2026-11-29: after the first phone install

| Ruling | State |
|---|---|
| "50% zoom is getting too small, need to cap it at 70% and zooming it at 150%" | Built: zoom runs 70% to 150% (was 50% to 200%). |
| "typing animation on reciveing message and pop open animation as well" | Built: a radio panel pops open from its left edge with a slight overshoot, the line types out at 48 letters a second while the face talks, and it shrinks and fades when the last line is done. A tap finishes the typing; a second tap moves on. |
| "when a building loses power it either ceases to function or functions at half capacity, a power icon with animation is showed above the building" | Built: guns and Watchtowers stop (a tower sees only 2 cells); barracks, factory and lab work at half speed. A blinking struck-through power symbol hangs over every unpowered building in view, the enemy's too, so cutting his power shows. |
| "once walls get reinforced, they get black rectangular barrier (panel) over them on the center part" | Built with Composite Walls: a dark armour plate on the centre of each wall section; the rest of the wall keeps its look. |
| "each command center holds capacity of max buildings of each type, except for power, wall, and tower... it shows 2/2... 2 barracks, 1 factory, 8 bunkers 8 at guns" | Built: per command centre (the High Command and each finished Command Post) 4 Barracks, 2 Armour Factories, 1 Lab, 10 Bunkers, 6 AT Guns, 1 Command Post (eased from 2 / 1 / 8 / 8 after the first phone games: "otherwise game is getting at stalemate"); Power, Walls and Towers unlimited. The build tile shows have/limit in its top-right corner, red at the limit. The opponent obeys the same limits. Bases placed by a map may hold more. |
| "barracks and factory should be easier to differentiate from others without breaking color scheme" | Built: the barracks roof carries two large team-coloured rank chevrons pointing down, the factory a large team-coloured cog over its vehicle door, a taller crane and hazard-striped door posts (`view/model_kit.gd`). |
| "wall upgrade research depends on the number of walls built, upgraded walls are 10 more expensive but research cost increase by 5, you can reduce the base price by 100, also similarly vehicles upgrade or infantry upgrade makes the unit very slightly more expensive and during upgrade half the cost of additional price added... standard upgrades stay as is" | Built (`World.price_unit`, `price_building`, `research_cost`). Hardware upgrades (the five infantry items, the five armour items, Extended Rails, Composite Walls) cost 100 below list plus half the surcharge for every unit or wall section they re-equip; afterwards each new one costs the surcharge more (5% of a unit's price per upgrade, 10 for a wall section). The research card says how many it re-equips. Everything else keeps its fixed price. A cancel refunds exactly what was paid. |
| "increase research time by 20% base" | Done: every research item takes 20% longer. |
| "nerf enemy, at hardest not needed, at other 2 levels 50% and 75% of current enemy unit production rate, giving an edge to players" | Done: the opponent's barracks and factories train at 50% speed on Recruit and 75% on Normal (Veteran unchanged), `Tables.AI_LEVELS[...]["production"]`, `World.s_prod_pct`. Scripted wave sizes are unchanged. |
| "when passing through a small passage many allies stop moving at all... they completely give up on movement" | Fixed. Found by `tools/choke_bench.gd`: a few idle soldiers in a one-cell gap jammed a 36-unit group for good (0 arrived, 8 gave up, the rest stuck), and every unit that gave up became one more blocker. Now an idle friend in the way steps a few cells on, out to open ground, and a blocked unit keeps looking (round the crowd, then straight through, with pauses) instead of dropping its order; it stops only next to its own spot or after eight tries with no progress. A test covers the jammed gap; every campaign map passes a group-crossing check (`tools/choke_maps.gd`). Second pass, after it happened again at a fought-over bridge in Mission 1: a unit no longer drops its order after eight fruitless tries if its goal can be reached at all (a full search ignoring other units), it keeps looking every few seconds until the jam clears; and an attack-moving unit lets go of a target it cannot get any closer to (across water, past a jam) for a few seconds instead of standing at the edge. The owner's autosave was pulled from the phone and replayed (`tools/save_probe.gd`). The same replay found the Mission 1 script stuck on Wren's objective (an objective step checked in the wrong order), now fixed. |
| "not soo large aoe, bit more targetted", "a better solution of not hurting can be let it hurt, just reduce the damage a lot it should be job of player to send in right units", "attack order should not freeze units" | Zone radius 3 (was 5), and 3 round a lost focus target. Every unit attacks anything: small arms do one point a shot to armour and concrete (the damage rule's floor), and they still prefer what they kill quickest when they have a choice; the weapon-based skipping, splitting and stepping back were removed. No freezing (`tools/freeze_bench.gd`, three cases, none frozen): a target a unit cannot close on for 5 s is ignored by it for 20 s, a zone with nothing left that it has not given up on ends the order, and a lost focus target becomes a tight area assault. |
| "the difference between move & attack and just attack should be attack one should be an aoe thing in that area units attack whatever they can attack" | Built as three commands. MOVE goes, firing back on the way. ATTACK then a tap on the ground clears an area (radius 5 cells, a dashed red ring while the selection works on it): on the way units answer only what is within their own reach; near the zone they take enemies inside it (units in sight, buildings already seen, walls left out unless they bar the way); each takes what it can hurt (small arms never shoot concrete or armour), armed targets first, then quick kills and near ones, and a target drawing enough fire is left to others; a target inside the zone is chased however far it is, one that leaves the zone is let go; with nothing known left in the zone they hold it. A tap on an enemy is focus fire, which becomes an area assault round where the target was last seen once it is gone. The opponent's attack-moves are unchanged. `tools/area_bench.gd`: zone of 8 units, a bunker and a plant cleared in 39 s, the squad outside and the HQ beyond untouched, no rifle aimed at a building. |
| "found the movement issue, its because of attack, its attack which is buggy" | Found and fixed (`tools/attack_bench.gd`: 40 units told to attack an enemy beyond a gap all stood idle, none got through, no enemy was hit). A direct attack order was cancelled into "stop" the moment its target died or went out of sight (a spotter moved, the enemy stepped behind a wall or into woods), so the whole group froze where it stood; a chasing unit asked for a new path every 0.8 s even when its target had not moved, so a big group starved the path budget and stood in line; and the "let go of a target you cannot reach" rule turned an attack into a stop. Now a lost or dead target turns the order into an attack-move to where it was last seen (updated while it is seen), units arrive loosely around that spot, chasers plan again only when the target has moved or the way is used up, and a tap must land nearly on an enemy to count as an attack (a move near a fight stays a move). Same test now: all enemies killed, 32 of 40 through, none idle. |
| "if there is no path to reach it should try to get as closer as possible" | Built: a goal no unit can reach (across water with no crossing, inside walls, on rock) becomes the nearest point that can be reached when the order is given, so the group lines up as close as it can get; a goal that becomes unreachable on the way is swapped for its nearest reachable point too. Tested with a river that has no crossing. |
| "if group is empty tapping it should allow to add units... both ways" | Built: tap an empty group with units selected and they go in; tap it with nothing selected and it lights up, and the next units you select go in (tap again to cancel). |
| "skirmish map on menu shows bridges wrong", "they should be on the river" | Fixed: the survey map marks each real bridge and ford where it is, turned to the river there (`skirmish_screen.gd` `_find_crossings`); the river runs on under them. The key reads 3 defended bridges and 2 defended fords. |
| "settings should be a cogs icon in menu somewhere on top right, we will need this extra space for future game mode options" | Done: SETTINGS left the main column for a cog button top right (`MenuKit.CogButton`), beside the live tag. The column holds only ways to play. |
| "another run/review on optimization of game, helps reduce stress on device, my phone gets hot ... 30 fps is mostly fine with good quality" | Done without lowering quality: 30 fps cap on phones (Smooth 60 fps in Settings), interface and view work cut per frame, a cheaper ground shader with the same look; see "Second pass" under the performance table. A built-in benchmark (`--bench`) is ready for the phone. |
| (found while making store screenshots) CANCEL / BUILD HERE covered the BUILD tab on 16:9 screens with the phone interface | Fixed: the bar centres in the free strip between the left-hand controls and the command card, or sits just above the card when that strip is too narrow (`Hud._place_layout`). The owner's 2340 x 1080 phone keeps the old position. Also: the phone debug build never asked for the vibration permission, so haptics could not work on it; it does now. |
| "once done prepare for play store and steam launch" | Prepared in `store/` (listings, app content and data safety answers, privacy policy, launch checklist with owner actions), store art, release builds and Steam upload scripts; Settings > Credits and licences added. Open decisions for the owner are at the top of `store/LAUNCH.md`. |
| "some vehicle still feel too fast, lower them all by 30%" | Done: every vehicle is 30% slower (`Tables.UNITS` periods: scout car 32 to 46, fighting vehicle 44 to 63, tank 50 to 71, rocket artillery 58 to 83). Against foot pace: scout 1.54x, fighting vehicle 1.12x, tank about the same as a rifleman, artillery 0.84x. Tuned Engines scaled to match (-5 to -7) so it still gives about 10%. |
| "funds power unit & time become their own individual pills, allowing them to be highlighted differently... when power for some building is down it starts blinking, units dying that one blinks" | Built: four pills. Power blinks red while any of your buildings is unpowered or demand is over supply; Units flash red when one of yours dies and hold an amber edge at the unit limit; Funds flash green on a payout and red when something cannot be paid for; Time pulses amber through the last 30 s of a countdown. |

## Rulings of 2026-11-29: training for first-time players

A new player the owner sent the game to "was confused how to use it".

| Ruling | State |
|---|---|
| "need a step by step teacher, highlighting buttons" | Built: the coach (`ui/coach.gd`). One instruction at a time on a card beside its target, a soft spotlight lowering the rest of the screen, a marker on exactly what to touch (an outline on a button, a sight on a unit, a pin on a spot, the dashed edge of an area to attack, brackets on a building) and a fingertip showing how (tap, hold, drag, pinch; a pointer and the wheel on desktop). Locked steps let only the target be touched, plus pause; a tap anywhere else nudges the card. Steps that explain a piece of the HUD wait for a tap anywhere. Wording follows the input: tap on a phone, click and right-click with a mouse. |
| "initially the interface is too overwhelming... it needs to be lean and items should appear one by one" | Built for the two training levels only (`"lean"` in `data/campaign.gd`): Training 1 opens with nothing but the pause button; every control pops in, with a flare, at the moment it is taught. Every mission shows the whole interface. |
| "teach them like babies, click here (highlight) then click here to move" | Training 1 starts with one soldier: tap him, tap the glowing spot. Then look around, zoom, the map, the troop count, ALL, orders, ATTACK, INF / VEH, MOVE. |
| "oh you are under attack, defend, select troops send them here" | Training 1: an ambush on the road with the action slowed to 12% until the player has grabbed everyone and hit back. Training 2: a patrol on the firebase, met with ALL, ATTACK and a tap on the bridge. |
| "full guided and scripted tutorial, eases later into the open world" | Each level eases from locked steps to steps that only point to an objective with no pointer at all; help (the pointer, then a SKIP) comes only if the player stalls. Training 2 ends with a second patrol left wholly to the player. |
| "also probably will require to teach hud and elements" | Funds, power, troop count, the clock, the map, objectives, INTEL, squads and BOX each get a card when they appear; squads, BOX and INTEL are done once, not only read about. |
| "check with codex for review on tutorials" | Reviewed by Codex (`tools/review/tutorial_prompt.md`). First verdict fix 6/10; every issue was acted on: no lesson skips itself any more (help, then SKIP), the ambush all but stops the action, precise markers in place of broad circles, lighter dimming and one outline, cards placed against every panel, placement taught on the first building, the platoon handed back before free play, the end of Training 2 made a defence loop instead of a glossary. |
| (found by playing the training with a scripted first-timer, `tools/coach_drive.gd`) a first-timer who sends everyone at Training 1's forward post loses the whole platoon to its bunker | The bunker is gone from that post (watchtower, generator and riflemen remain): Training 1 is winnable by sending everyone at once, or by tapping ATTACK again and again. Bunkers are met in Training 2, where the player builds one. Ortiz no longer advises sending the fighting vehicle in alone (it loses). |
| "improve on the avatars of characters" | Reworked (`ui/portrait.gd`): a closer crop, a warm key light from the left with a real shadow side and a rim light in the channel's colour, eyes that glance about and lids that blink, brows and nods while talking, a breathing sway; drawn three times larger and shown through a camera-feed shader (smooth shrink, slight grade, chromatic fringe, fine grain, vignette) with a burst of interference when the speaker changes. |
| "when enemy starts to retreat, some of them show a tiny retreat bubble... similar for last stand" | Built: when the opponent orders a group back, three of it (first, middle, last) call FALL BACK!; on a last stand, LAST STAND! A small speech bubble over each, following it for 2.4 s, only where you can see it (`World.shout`, `EV_SHOUT`, `Hud._draw_shouts`). |
| "when building is low on [power], build in nav also gets the low power icon" | Built: the BUILD tab wears the blinking struck-through power mark while any of your buildings has no power or demand is over supply. |
| "in low power construction does not start, it waits for power to come, else just skeleton of the building is there" | Built: while a side asks for more energy than it makes, its building sites that will need power stand still (power plants and walls still go up, so it can always be put right; the opponent already builds power first when short). A site shows its frame: steel beams above the part already built, glowing warm while it goes up and pulsing red while it waits, with the no-power mark over it. A word says so when it starts, and the placement bar warns before placing ("Not enough power: it will wait for a Power Plant"). |
| "once a new intel is received intel also gets a notification like dot" | Built: a pulsing red dot on INTEL when something new is learned (an enemy upgrade, an enemy building, a new kind of enemy unit), until INTEL is opened. |

## Rulings of 2026-11-30: name, type, less text, a game's look, building rules

| The owner said | What was done |
|---|---|
| "rename the game as Art of Warfare" | Not done: the learnings come from Art Of War 2 (HeroCraft), and this plan uses none of its names. "War Commander" was checked next and is taken (Kixeye's trademark and its 10M+ download mobile RTS). The name stays War Within Us. |
| "keep it but the sub title should say, inspired by Art of War ~ Sun Tzu" | The subtitle under the title on the main menu and the splash reads "Inspired by The Art of War ~ Sun Tzu" ("The" added: the book's title, and it keeps clear of HeroCraft's game). Store art and listings keep MONEY · POWER · SUPPLY. |
| "fonts on main menu is kinda sad... title font... looks weak... square monospace fonts for general text"; then, of a Martian Mono + Tektur try, "nope, not liking it, ask codex for guidelines" | Codex's type guide (build/font-guide/guidelines.md): Oxanium (squared, chamfered) for the title, headings and every figure, its digits sharing one width so running numbers do not jitter; Chakra Petch (square but proportional) for every word. An all-monospace interface reads as a terminal; mono-width figures keep the wish where it helps. HUD captions under 15 px gone or raised; the splash title redrawn in Oxanium, solid, without glow or wear. |
| "reduce the texts throughout the game, no one reads the campaign description so why keep it, only info" | The campaign premise, the mission blurbs, the briefing's Situation paragraphs, the skirmish paragraph, every settings description, the main-menu sentences and the explanatory mottos are gone from the screens (the text stays in campaign.gd for the stores). What is left is names, places, figures and orders. |
| "the last stand does not look like the bubble which is said by troops, instead looks like a ... generic ui, same like the menu" | Shouts are speech balloons with a tail on the speaker's head, springing out of it: FALL BACK! rounded, LAST STAND! angular with red lettering, two at most at once. The menus were rebuilt on Codex's art direction (build/font-guide/art_direction.md), "a forward command station over the live battlefield": the campaign is an operational map of the province with a dossier; the briefing shows the mission's real ground with the objective ringed; the skirmish map is the screen's main content; settings are ruled rows; the main menu is one column with the right left open on the battle; cut corners gone; amber only for the next action. |
| "one is not allowed to build in fog of war, or an aoe with enemy presence ... enemy kept building right in front of me" | Rule for every side: every cell of a new building must be in sight now, and no enemy unit the builder can see may stand within 6 cells (`World.BUILD_CLEAR`); a site already going up pauses while one does, shown as its red frame. Moving a building and rebuilding a ruin obey the same rule. Training 2 teaches it ("You can only build where you can see": send the troops up the road before the bunker). |
| "under construction buildings take 50% more damage" | Rule: a building site takes half as much damage again (`Tables.SITE_EXTRA_DAMAGE_PCT`). |
| "the wren's backup team is too small, add some vehicles there ... 8 vehicles and 15 heavy gunners and 5 assaults" | Mission 1: Wren's relief column at dawn is 3 Battle Tanks, 3 Fighting Vehicles, 2 Scout Cars, 15 Rocket Soldiers (the heavy gunners: there is no machine-gun class) and 5 Riflemen (the assault troops). Her radio line says so. |
| (from the review loop) the menus' maps looked like a debug diagram | The briefing, the skirmish setup and the campaign dossier show each battlefield as the game draws it, seen straight down (`tools/map_render.gd` renders `assets/maps/<map>.jpg`); the drawn survey remains as the fallback. |
| "dont do what your first instinct says ... break free of that" (the redesign of the screens stuck at 6-7) | The design language comes from how real armies draw, not from other games' interfaces: NATO APP-6 symbols (friendly blue rectangles, hostile red diamonds, type marks inside) and tactical graphics (objective outlines named OBJ, axes of advance, phase lines) over the battlefields as the game renders them. The campaign is the operation drawn on the rendered province (`CampaignMaps.province()`); briefings and the skirmish map carry the same marks; unit cards carry their unit's symbol; shouts are oval speech balloons with a curved tail (`ui/mil_sym.gd`). |
| "this session you reverted lots of my design decisions, too bad, first check everything in version control" | Everything is now committed (branch `work/game-2026-11-30`). The owner's HUD is restored and locked: the separate FUNDS / POWER / UNITS / TIME pills with captions, each with its own light (and room for its own tap action); ALL / INF / VEH over the minimap with I / II / III / BOX on the rail beside it; a command card that keeps one size. A reviewer's score never overrides a decision the owner has made. |
| "move labs above near pills with calling it research ... research is now a almost full page screen which has tabs, info with pictures and then start research button" | RESEARCH sits beside INTEL in the top-right strip (with a bar for the project under way) and opens a near full-page research screen that pauses the battle: a tab per group, every project as a card with its picture and state, the chosen one explained (what it does, cost, time, what it needs) with START RESEARCH, or why it cannot start. Selecting a Research Lab opens it too. The card no longer has a research tab. |
| "the ... enemy shouts is to big make it smaller, and improve wording" | Smaller balloons; falling back says one of Retreating! / Run! / Falling back! / Oh no!, a last stand one of Until death! / No mercy! / No running! / Kill them! / I die fighting!, picked at random per soldier. |
| "keep codex into a review loop and get it all fixed" | `tools/review_menu.sh` now reviews the five menu screens, the in-battle HUD and the shout bubbles; rounds are kept in build/review-menu/. |
| "bring game time closer to pause button" | The TIME figure now sits in the top-right strip, between INTEL and pause: RESEARCH, INTEL, TIME, pause. It keeps its caption and its countdown light. |
| "all these pill show info in details like the upcoming research page" | Tapping FUNDS, POWER, UNITS or TIME opens a figures screen built like the research screen (tabs, pictures, one action pinned at the foot); the battle waits while it is open. FUNDS: what each High Command pays and when, earned, destroyed and lost. POWER: supply and demand by building with pictures, what is switched off or waiting, and BUILD POWER PLANT (this replaces the floating BUILD POWER PLANT button; a short "Low power" toast warns instead). UNITS: the army by type, how the limit is made up, every building limit, and BUILD COMMAND POST. TIME: objectives, the times for three and two stars, and the battle record. Back closes it. |
| "limit barack to 4 per hq, 2 factory, subsequent hq increase limit by 2 & 1 respectively essentially 50% quota up for all limited item for secondary hq's ... no direct limit to be added for this" | Building limits: the High Command gives the full quota (4 Barracks, 2 Armour Factories, 1 Lab, 10 Bunkers, 6 AT Guns, 1 Command Post); each finished Command Post adds half as many again, rounded down (+2 Barracks, +1 Factory, +5 Bunkers, +3 AT Guns, +1 Lab for every two posts). The Command Post's own half of one rounds down, so a side holds one post besides its High Command: that is what limits creeping toward the enemy base, with no rule about distance. Replaces the ruling above of a full quota per centre. |
| "in selected items the breakdown of selected units are not required ... the empty spot left if move shows group name if selected & number of units, if not assigned to group just then just the number of units" | The SELECTED tab no longer lists the selection by unit type. The tile left of MOVE shows how many are selected: the figure over UNITS, or in amber over GROUP I / II / III when the selection is exactly a saved group. |
| "the movement does not flows like unit moving ... the circle should just translate to that point all at once, making it look like everyone undestood the orders as one, and only units which cannot translate need to calculate individual paths" | A gathered group marches as one body (`World._march_plan`): each unit standing in the group's cluster keeps its place, the whole shape shifts so its middle comes to the point ordered, everyone steps off in the same tick and keeps the slowest member's pace, and a soldier keeps his place inside his cell. A unit whose straight way is barred keeps its place and finds its own way there; one whose place would be on rock, water or a building is sent to the goal the usual way. A scattered group still gathers at the point as before, and from then on marches. Applies to move and attack-move, and to every side. |
| "closeby static units / one unit can have people farther apart as well, so closeby packed units should behave as one, need not static" | The march no longer asks for one gathered, standing group. The units ordered are sorted into clumps (units within 2 cells of one another); every clump of two or more moves as a body of its own, wherever the rest of the selection is. The largest takes the point ordered; each other clump is set down whole beside it, on the side it comes from; units on their own fill in round them. Units already moving count the same as standing ones: a body steps off together once its members have finished the step they are on (at most 0.8 s), so an order given mid-march turns the whole body at once. |
| "will need 10 more units 6 more vehicles at mission 4, and ap rounds and out of 6 additional vehicle 4 launchers" | Mission 4 (Silent Battery) starts with 38 units instead of 22: 4 more Riflemen, 4 more Rocket Soldiers, 2 more Marksmen, 2 more Battle Tanks and 4 Rocket Artillery. AP Rounds (infantry damage +30%) is granted from the start. |
| "at mission 4 no need to show money as it has no value there" | A battle with nothing to build, train or research (a strike with no base) shows no FUNDS figure, no FUNDS page and no bounty figures over kills. |
| "remember where the original command was issued for during combat as the frontlines keep falling the soldiers behind move closer then attack short movement upto 2 units at more tha 60% health is prioritized to enable rear forces to also come closer ... tighter spaces" | In a fight, a unit firing from where it stands with a friend held up behind it steps one cell nearer its target, 2 cells at most for one target, and only while its health is over 60%: the fresh go forward, the hurt hold, and the rear comes up into range (`World._press_forward`). Artillery never does. The unit's order stands throughout: when the fight ends it goes on to where it was sent, or back to its post. The group march is unchanged for the way there. |
| "since at guns require vehicle factory don't show them on the maps which dont allow factory, same with power, should not call out on each one" | General rule, not per level: the HUD shows nothing that can have no use in the battle. A building is offered only if what it needs first can be had (allowed, or already standing), so Mission 3 shows no Anti-Tank Gun. The POWER figure and its page are hidden where the side has no building and can build none (Mission 4), as FUNDS is where nothing can be bought. |
| "for the group movement to work, units have to be tightly packed first, it should not work when almost all units are scattered ... more than 1 bundles ... one straight line of units should not count as tightly packed ... [units with a gap between them] shouldn't march" | A bundle is units in the same or touching cells (no gap), two or more, and not a straight line (a row, column or diagonal three times as long as wide). A selection marches only when at least half of it stands in such bundles; otherwise every unit makes its own way to the point, they pack there, and the next order is a march. Each bundle of a selection is its own march. |
| "close packing is not perfect, review this and fix ... vehicles share info which position they are going to be taking ... vehicles closer to the target get to reserve the space first" | Reviewed and reworked (`World._pack_plan`, `_resettle`, `_held_cells`). Found: places were handed out row by row from one corner (a lopsided bundle), units were sent to the far side and blocked by friends already standing, a blocked unit stopped up to two cells off, and places behind a rock or wall could be given. Now: the group is given exactly the cells it needs, the nearest to the goal on ground joined to it (four soldiers to a cell, a vehicle to itself); every unit knows the place every other stands on or is bound for, so no two are sent to one place, across separate orders too; the unit that will arrive first reserves first and takes the free place nearest the goal, so the bundle fills from its middle outwards; a unit kept off its place goes round, waits for one crossing it, or takes the nearest place that is no one's. A march needs a bundle that is tight (no more cells than it needs, give or take one in five) and at least a quarter of the selection. Measured over 72 random gatherings (open ground and a real map): 0 units left apart (11 before), 3 cells over the ideal in all (187 before). |
| "at the end of march, always run a repack, this will ensure that even multiple bundles converge ... each individual bundle gets repacking as march end for them at different time" | Every body closes up when its own march ends (`World._close_up`): each of its units, the one nearest the point ordered first, takes the free place nearest that point if it is nearer than where the march set it down. A body set down beside another closes the gap, one that was not round becomes so, and bundles that marched apart end as one close group round the point. A round, tight body does not move again. |
| "there's some flickering" (the battle HUD) | Lists that are rebuilt (objectives, research, INTEL) were emptied with queue_free alone, so for one frame old and new rows stood together: in a countdown mission the objectives panel doubled in height and snapped back once a second. They are emptied at once now (`Hud._clear_box`); `level_shot.gd --watch` lists any control that keeps changing back and forth. |
| "in the levels where vehicles are not available there instead of inf & veh selection we need home & all & idle ... under no circumstances the nav above map gets larger width than the map ... in minimap, the units should look deeper in shade" | Where the side has no vehicle and can train none, the strip over the minimap is HOME (camera to the High Command, or to the start in a strike), ALL and IDLE (selects every unit with no orders; shows their count). It becomes ALL / INF / VEH when vehicles arrive. The strip is exactly the minimap's width, three buttons at a time. Units on the minimap are drawn in a deep, saturated team colour: a soldier 1 px, a vehicle 4 x 4 px, buildings as before. |
| "get reviews on external ui & menu and finish that, use codex & agy" ... "go ahead fix inconsistencies and poor design, not game play not hud" | `tools/review_menu.sh` now asks two reviewers, Codex and agy (read-only), about every menu screen; the pause, victory and defeat menus are reviewed with the front end. Rounds 9 to 12 are in `build/review-menu/`. What changed: no cut corners or gloss in any menu (`MenuKit.soft`; the cut plate stays the battle HUD's); one track for pickers and OFF/ON switches; BACK with its word on the left margin; main menu lines flush with the title and REVIEW BRIEFING bound to CONTINUE; the campaign dossier beside the map at its height, with the level's whole ground and objectives, the same four record figures won or not, NEXT always amber; the way through the campaign on a dark underlay, bowed clear of marks; briefing marks kept apart and out of the objective's outline, with a key; skirmish with one heading and a larger map; pause and result screens in the front end's manner with amber only on the next action. The battle HUD's layout and the game's rules were not touched by this work. |

## The opponent, in the owner's words

> "the enemy also doesn't know anything through fog of war, and does not
> magically know everything, the first waves it sends recon units to
> understand positions, then small unit to test the strength then it
> guesses the strength at the location, might send forces from different
> sides to know strength at different locations to find weakness and then
> attack properly, it pulls back when majority of its forces are destroyed,
> the enemy is always smart just at lower levels it damages less, and sends
> units less frequently and/or smaller units"
>
> "Almost every enemy attack has a motive, a game theory method to gather
> info, win territory, create diversion etc."

How [`skirmish_ai.gd`](game/sim/skirmish_ai.gd) does it:

| Asked for | Built |
|---|---|
| Knows nothing through fog | It remembers only buildings its own units have seen and forgets them when it sees they are gone. A test checks this. |
| Recon first | One fast unit visits the least recently seen place of interest and comes home. No main attack leaves before recon has. |
| Small units to test strength | A probe of three cheap units. What it loses sets the strength estimate for that sector. |
| Guess strength per location | An estimate per 8 x 8 cell sector from units and defences seen, raised by losses taken there. |
| Different sides, find the weakness | Three approaches per target (front, left, right); it stages on the one with the lowest estimate and strikes the weakest known building. |
| Diversion | With eight or more free units, the fastest few hit a far target just before the main attack. |
| Pull back when most are lost | A group retreats below 45% of its starting strength (55% for probes and diversions, 70% for recon). A main attack is called off at the staging point if the estimate has doubled. |
| Same brain at every level | Levels differ only in damage dealt (65 / 85 / 100%), time between offensives and strike size. Shown on the setup screen. |
| Last stand, recon that fights | See the rulings above. |
| Every attack has a motive | Each mission logs its reason. Run `tools/ai_match.gd` to read them. |

Not built yet from the proposal: holding ground as a goal of its own
("win territory"), and raids rarely trigger because bases are compact.

## The bar

This section is the owner's intent in the owner's words. It outranks every
table below. Where a piece of the plan and this section disagree, this
section wins.

> "make this game the best game played with interest"
>
> "a killer and extremely fun to play game, a game which I would play myself"
>
> "keep minds like mine occupied throughout, not too much complications I
> give up, not too simple that it's boring, just the right amount"
>
> "good visuals, super quality"
>
> "2026 picture quality, cool but simple animation of high quality"
>
> "if you pacify it in plan we will get something which is mediocre"

What that means for the work:

- **Mediocre is a failure, not a stage.** "It works" never closes a piece.
  A piece closes when it is something to be proud of.
- **The owner's verdict is the test.** Not a checklist, not a frame
  counter. Does the owner pick up the phone to play it again without being
  asked?
- **Nothing gets softened to make it easier to build.** If a piece cannot
  reach the bar the way it was planned, the approach changes. The bar
  stays.
- **Bad news is said out loud.** When something falls short it is reported
  as short, with what it would take to fix.

What counts as mediocre, so it can be caught early:

| Symptom | Where it shows |
|---|---|
| More than about 15 seconds with nothing worth deciding | Economy pacing, wave timers |
| A moment where the player feels lost or buried in options | Menus, research list, tutorial |
| A unit or building that looks like a placeholder | Models, materials, lighting |
| An animation that pops, slides or floats | Movement, turrets, deaths |
| A shot or explosion you see but do not feel | Effects, sound, camera shake, haptics |
| A tap that needs a second try | Touch targets, gesture handling |
| A win that felt handed over, or a loss that felt unfair | Opponent behaviour, balance |
| A mission you would skip on a replay | Mission design, story |

Any one of these, found in play, reopens the piece that caused it.

## Decisions so far

| Decision | Choice |
|---|---|
| Name | **War Within Us**, chosen by the owner (see [Name](#name)) |
| Engine | Godot 4.7.2, native builds, Android first |
| Test device | The owner's Android phone. Every milestone ends with an APK to install. |
| Priority | Fun first. A killer game the owner cannot put down, before any extra content. See [The bar](#the-bar). |
| Play style | You manage the commerce and logistics of a war: money, power, production, research. Units fight on their own judgment. |
| Depth | The original's level of complexity, which got it right. No more, no less. See [Complexity budget](#complexity-budget). |
| Logistics | The economy of the learnings (money, power, production) plus roads and terrain. No supply-line system. |
| Parties | Real nations and coalitions. Two at launch, built so more can be added as data. |
| First theatre | NATO vs Russia, located in Ukraine. Real countries and coalitions; no real battles and no real leaders. |
| Balance | Every party fields the same classes at near-equal power. Each party has its own signature look. |
| Story | One campaign per party, each with its own story |
| Terrain | Gives quiet advantages inside the existing rules |
| Visuals | 2026 picture quality; few animations, each done well |
| 3D models | Built in code |
| Scope | Campaigns plus skirmish against an AI |

## What this is, and what it is not

The learnings describe Art Of War 2 - Global Confederation, whose code, art,
text and maps belong to HeroCraft and Gear Games
([README limits](target/learnings/README.md)). This project is **not a port**
of that game. It applies what the learnings teach about how such a game
works.

| Taken from the original (how things work and read) | Made new (what things are) |
|---|---|
| The rules: timer economy, energy budget, armour formula, scripted missions | Every model, building and HUD element |
| Scale relations: soldier vs tank vs building footprint | Every map layout |
| Top-down readability: silhouettes, team colour areas | Parties, classes and their names |
| Hull / turret / muzzle layering for animation | Story, characters, dialogue |
| Effects vocabulary: tracers, smoke, craters, wrecks | Music and sound |
| The balance formula shapes | The class table and its tuned numbers |

## Pillars

1. **The manager's war.** The player wins by funding, powering and supplying
   the fight. This is the economy of the learnings
   ([build/05](target/learnings/build/05-economy-recipe.md)) kept as the
   centre of play, at the original's depth.
2. **Parties are data.** A party is a content pack. Adding one never touches
   the rules code.
3. **Same classes, signature looks.** One shared class table sets power. A
   party changes how a class looks, sounds and is named.
4. **Terrain matters quietly.** Ground gives small integer nudges to rules
   that already exist. No extra panels, no pop-ups.
5. **Every party has a story.** Each campaign is told from that party's side
   by fictional characters.
6. **Looks like 2026 on a phone.** Modern lighting and materials, and a
   small set of animations polished until they feel good.

## Complexity budget

The aim is a game that keeps a busy mind occupied the whole time without
ever feeling like homework. The original hit that balance, so its size is
the ceiling here.

| What the player juggles | The original | Budget here |
|---|---|---|
| Resources | 2: money and energy | 2 |
| Unit classes per party | 7: three infantry, four vehicles | 7 |
| Buildings | 8 plus walls | 8 plus walls |
| Research items | 24, in five short chains | About 24 |
| Special unit modes | Deploy / siege on a few units | The same few |
| Workers, gathering, unit abilities to trigger by hand | None | None |

Sources: [reference/01](target/learnings/06-reference/01-units.md),
[reference/02](target/learnings/06-reference/02-buildings.md),
[reference/03](target/learnings/06-reference/03-research.md).

Why the original holds attention, and what to protect:

- **A decision is always a few seconds away.** Income lands every 12.8 s,
  a queue finishes, a research completes, a wave is on its timer
  ([gameplay/01](target/learnings/gameplay/01-money.md),
  [gameplay/11](target/learnings/gameplay/11-enemy-ai.md)).
- **The sums fit in your head.** Energy needs are 0 to 3 per building
  ([gameplay/02](target/learnings/gameplay/02-energy.md)).
- **Units look after themselves.** They pick targets, hit back and call
  for help, so attention goes to the plan
  ([gameplay/11](target/learnings/gameplay/11-enemy-ai.md)).

The rule for anything new: it must hide inside a rule that already exists,
or replace something. Terrain passes this test because it only nudges
existing numbers. Supply lines fail it, so they are out.

## Build order: fun first

The phases below are grouped by subject. The order of work is set by these
milestones, so there is a game to play as early as possible.

| Milestone | Contents | Judged by |
|---|---|---|
| A. First playable | One skirmish map, one skin kit used by both sides, the whole core loop: economy, building, training, combat, terrain, a simple opponent, touch controls. Pieces 0.2, 0.3, 1.1 to 1.8, a first cut of 1.13, 2.1, a first cut of 2.3, 3.1 to 3.4. | You play it on your phone |
| B. Fun pass | Tune the tables and the feel until the game is hard to put down. As many rounds as it takes. Nothing else starts before this passes. | You keep playing after the test is over |
| C. Looks and sound | The rest of phase 2 and 3, second skin kit | Screenshots and feel |
| D. Story and content | Story bible, both campaigns, skirmish maps, the "add a party" proof | Campaigns playable end to end |
| E. Ship | Phase 5 | Signed build |

Party extensibility stays in the architecture from the start because it is
cheap there. Content for further parties waits until after milestone D.

## Parties, sides and classes

The words used in this plan:

| Term | Meaning |
|---|---|
| **Nation** | A real country |
| **Coalition** | A real alliance of nations, such as NATO |
| **Party** | What the player picks: a nation or a coalition, shipped as one content pack |
| **Side** | One seat in a battle (1 to 8). Each side plays one party. |
| **Team** | Sides that are allied in a battle and share vision |
| **Class** | A role with fixed stats, such as rifle squad or main battle tank |
| **Skin kit** | A party's models, colours, sounds and names for every class |
| **Trait** | A small stat nudge that gives a party flavour, capped at 10% |
| **Theatre** | A location with its maps and campaigns. The first is Ukraine. |

How a party pack is put together:

| Layer | Shared by all parties | Per party |
|---|---|---|
| Rules | Class table: price, health, armour, speed, sight, weapons | Up to a few traits, each within 10% |
| Look | Footprint, muzzle points, selection size | Skin kit: silhouettes, details, palette, markings |
| Sound | Mix levels, event hooks | Weapon sounds, voice lines, music theme |
| Text | String keys | Class names, briefings, dialogue |
| Story | Mission script format | Its own campaign |

The original fixes two sides in its indexing and gives the computer side
special cases ([build/03](target/learnings/build/03-architecture-you-can-copy.md),
[gameplay/01](target/learnings/gameplay/01-money.md)). Here the number of
sides is a parameter from the first line of simulation code, and a
three-side battle is part of the tests even though launch content has two
parties.

Launch parties: **NATO** (a coalition) and **Russia**. Parties planned for
later are added as packs; a written "add a party" guide and a proof pack are
piece 4.6.

## Story

Direction for approval in piece 0.4:

- **Premise.** A fictional near-future escalation: a direct NATO-Russia
  conflict on Ukrainian territory that has not happened. It is not a
  retelling of real battles.
- **The player's role.** In each campaign the player is a theatre logistics
  commander. The story is about keeping an army paid, powered and supplied,
  which is exactly what the player does with their hands.
- **Two campaigns.** The NATO campaign follows a multinational supply
  command: many capitals, promises that arrive late, coordination as the
  struggle. The Russian campaign follows a rail-and-depot command: distance,
  attrition, keeping lines running under strain.
- **Shared ground.** Some maps are played from both sides. The learnings
  show one map serving an attack mission and a defence mission
  ([reference/04](target/learnings/06-reference/04-missions.md)).

Content guidelines, recommended because this is a real and ongoing war with
real victims, and because app stores review such content:

| Guideline | Reason |
|---|---|
| All characters are fictional. No real leaders or commanders appear. | Respect, and store rules on real entities |
| No real atrocities and no re-enacted real battles | The game is a hypothetical, not a commentary on events |
| Civilians are never targets and never score | Tone |
| Soldiers on every side are written as professionals | Each party gets a campaign worth playing |
| Real region, fictional town names (assumed, see open questions) | Avoids staging the destruction of real cities |

## Terrain

Terrain type is one more table indexed by cell. Each effect is a nudge of
one point to a number the rules already use, so the armour formula, move
periods and sight ranges do the work.

| Terrain | Effect | Rule it plugs into |
|---|---|---|
| High ground | +1 sight, and +1 range when firing downhill | Sight and range tables |
| Woods | Infantry inside get +1 armour and are spotted from 2 cells closer | [Armour formula](target/learnings/gameplay/05-damage.md) |
| Ruins and rubble | Infantry inside get +1 armour; vehicles move 1 tick per cell slower | Armour formula, [move period](target/learnings/gameplay/04-movement.md) |
| Road | Vehicles move 1 tick per cell faster | Move period |
| Mud and soft ground | Vehicles move 1 tick per cell slower; can be seasonal per mission | Move period |
| River | Blocked except at bridges and fords; fords are slow | [Walkability mask](target/learnings/04-data-formats/05-terrain-m-files.md) |

Why this stays subtle: one armour point removes 1 damage from a small-arms
hit and 10% from a heavy hit, so cover helps without deciding the fight.
Modifiers never stack past 2 points. The only display is a small marker on
the selection ring and on the unit card. Routing and target choice weigh
terrain, so the AI uses it too.

## Visual and animation targets

Art direction: a miniature battlefield diorama. Clean, readable models on
richly lit terrain. This direction makes code-built models look intended.

| Tier | Renderer | Picture features |
|---|---|---|
| Phone | Mobile | Physically based materials, soft sun shadows, baked ambient shading, bloom with filmic tone mapping, GPU particles, decals, animated water, wind-swayed vegetation, weather |
| Desktop | Forward+ | Adds screen-space ambient occlusion, volumetric fog and smoke lighting, depth of field. To be confirmed against the pinned Godot version in piece 0.5. |

Animation rule: few motions, each polished.

- Six motions per unit: move, aim, fire, take a hit, die, deploy.
- Driven by simulation state, so pictures never drift from the 10-step rules
  ([animations/03](target/learnings/animations/03-unit-animation.md)).
- Quality comes from easing, recoil springs, suspension rock on stopping and
  firing, scrolling tracks, dust and settling turrets.
- No motion capture and no long cinematic clips.

Limit to state plainly: code-built models give a stylised look. They will
not look hand-sculpted. Every model faces a turntable review against
[the bar](#the-bar). A model that falls short is reworked or replaced with
an authored glTF model through the same interface. It is never accepted as
good enough.

## Stack

- **Engine:** Godot 4.7.2, the current stable release.
- **Language:** typed GDScript, with the simulation as plain classes over
  packed integer arrays.
  - GDScript: built in, exports everywhere, fast enough for a few hundred
    entities at 10 steps per second.
  - C#: faster, but weaker mobile and web export.
  - GDExtension: native C++ speed, only worth it if profiling demands it.
- **Renderer:** Mobile on phones, Compatibility as a fallback, Forward+ on
  desktop.
  - Mobile: Vulkan/Metal, good lighting at phone cost.
  - Compatibility: OpenGL ES 3 for older phones, fewer effects.
  - Forward+: desktop-grade, the full feature set.
- **Verification:** three layers.
  - Rules: headless tests, run by `tools/test.sh` and on GitHub for every
    push. Working.
  - Pictures: `tools/screenshot.sh` renders through the Mobile renderer on
    a software Vulkan driver. Working in the cloud environment. It shows
    what is drawn, not how fast a phone draws it.
  - Feel: `tools/build_android.sh` produces a signed debug APK for the
    owner's Android phone. Building works in the cloud environment; the
    first install on the phone is still to be confirmed.

## Phase 0: Foundations

| # | Piece | Built on |
|---|---|---|
| 0.1 | Fill the gaps in the learnings: weapons and special modes, vision and fog, the seven missions one by one, building and effect animation, draw order and timing, the combat recipe. These notes are linked but missing (`gameplay/06`, `gameplay/07`, `gameplay/13`, `animations/04`, `animations/05`, `build/06`). Derive them from [`p.java`](target/learnings/source/decompiled/p.java) and [`a.json`](target/learnings/source/data/a.json). | [`weapons_table.py`](target/learnings/source/tools/weapons_table.py) |
| 0.2 | **Built, awaiting the phone check.** Project skeleton under [`game/`](game/): `sim/` (rules, no nodes), `view/`, `ui/`, `data/`, `parties/`, `tests/`; landscape lock; headless test runner; software-rendered screenshot run; Android export producing a first APK that opens on the owner's phone. Scripts are in [`tools/`](tools/). | [build/03](target/learnings/build/03-architecture-you-can-copy.md) |
| 0.3 | Class roster one-pager for approval: the shared classes by role, buildings, research list, and the trait budget per party. | Role coverage in [reference/01](target/learnings/06-reference/01-units.md) |
| 0.4 | Story bible for approval: premise, cast for both campaigns, mission outline, content guidelines. | [Story](#story) |
| 0.5 | Art direction sheet for approval: diorama look, lighting targets, design cues per party, quality tiers checked against the pinned engine. | [Visual targets](#visual-and-animation-targets) |

**Done when:** the missing notes exist, `godot --headless` runs an empty test
suite green, a first APK installs and opens on the owner's phone, and the
three approval documents are signed off.

## Phase 1: Simulation (no graphics, tested headless)

| # | Piece | Built on | Improvement over the original |
|---|---|---|---|
| 1.1 | Fixed 100 ms step, with smooth drawing between steps | [build/03](target/learnings/build/03-architecture-you-can-copy.md) | Catches up after a slow frame; the original just ran slower |
| 1.2 | World state in flat arrays for any number of sides; teams and a hostility table; save is an array dump; replay is an order log | [build/03](target/learnings/build/03-architecture-you-can-copy.md) | Side count is a parameter; separate arrays for units and buildings |
| 1.3 | Tables: shared class table, party packs with capped traits, terrain table; a validator and a balance-sheet printer | [build/04](target/learnings/build/04-put-your-numbers-in-tables.md) | Named columns; build time gets its own column |
| 1.4 | Grid movement: 8 directions, one unit per cell, turn rates, cell reservation | [gameplay/04](target/learnings/gameplay/04-movement.md) | A* routing; group orders spread over nearby cells |
| 1.5 | Terrain effects as one-point nudges to sight, range, armour and move period; routing weighs terrain | [Terrain](#terrain), [gameplay/05](target/learnings/gameplay/05-damage.md) | The original has blocked or open ground only |
| 1.6 | Money on a timer with falling returns, kill bounty, energy budget | [build/05](target/learnings/build/05-economy-recipe.md), [gameplay/01](target/learnings/gameplay/01-money.md), [gameplay/02](target/learnings/gameplay/02-energy.md) | Every side runs the same economy; power-off order is visible; short undo refund |
| 1.7 | Construction radius, round-robin queue, pay when work starts, rally point | [gameplay/03](target/learnings/gameplay/03-building-and-training.md) | Queue shown; no silent failures |
| 1.8 | Combat: armour formula, locked bullets, area shells, flame, target choice, retaliation | [gameplay/05](target/learnings/gameplay/05-damage.md), [gameplay/11](target/learnings/gameplay/11-enemy-ai.md) | Unit cards show the real damage |
| 1.9 | Deploy / siege forms as a type swap; vehicles crushing infantry | [build/04](target/learnings/build/04-put-your-numbers-in-tables.md), [animations/03](target/learnings/animations/03-unit-animation.md) | - |
| 1.10 | Fog of war and sight, shared per team | note written in 0.1 | Every side obeys fog |
| 1.11 | Research as table edits with prerequisite chains | [gameplay/08](target/learnings/gameplay/08-research-effects.md) | Descriptions generated from the numbers, so text cannot drift |
| 1.12 | Mission script: timeline commands for spawns, waves, dialogue, objectives, win / lose | [gameplay/12](target/learnings/gameplay/12-mission-scripting.md) | Adds event triggers (zone entered, building lost, kill count) and story beats |
| 1.13 | Opponents: scripted bases for campaigns; a skirmish AI with a real economy that works for any party and any number of sides | [gameplay/11](target/learnings/gameplay/11-enemy-ai.md) | Fixes the dead alarm zones; three difficulty levels |

**Done when:** a two-side battle and a three-side battle each run headless
from an orders file and give the same final state hash twice.

## Phase 2: 3D presentation

| # | Piece | Built on |
|---|---|---|
| 2.1 | Camera rig (tilted, narrow field of view, pan and zoom limits); terrain mesh with height, roads, woods, mud, water and bridges read from the terrain table | [data-formats/05](target/learnings/04-data-formats/05-terrain-m-files.md) |
| 2.2 | Lighting and picture pipeline for both tiers: sun, shadows, baked shading, bloom, tone mapping, weather | [Visual targets](#visual-and-animation-targets) |
| 2.3 | Model kit in code: shared chassis parts with fixed footprints and muzzle points, then one skin kit per launch party. Each asset is reviewed on a turntable screenshot. | Scale and readability from [animations/01](target/learnings/animations/01-sprite-sheets.md) |
| 2.4 | Unit animation: the six polished motions; hull, turret and muzzle turn independently; death reactions keyed to bullet, blast, flame or crush | [animations/03](target/learnings/animations/03-unit-animation.md) |
| 2.5 | Buildings: rise during construction, visible powered-off state, damage stages, collapse to rubble | [gameplay/02](target/learnings/gameplay/02-energy.md), [gameplay/03](target/learnings/gameplay/03-building-and-training.md) |
| 2.6 | Effects: tracers, arcing shells, rocket trails, explosions, smoke, scorch decals, craters, wrecks, dust, camera shake | Sheet list in [animations/01](target/learnings/animations/01-sprite-sheets.md) |
| 2.7 | Audio: weapon and impact sounds per party, unit acknowledgements, layered music. The original shipped one tune and no sound effects. | [assets/03](target/learnings/03-assets/03-fonts-and-sound.md) |

**Done when:** the phase 1 replay plays back in 3D at 60 frames per second in
the software-rendered test run, with both launch skin kits on screen.

## Phase 3: Touch controls and HUD (landscape)

| # | Piece | Built on |
|---|---|---|
| 3.1 | Gestures: one-finger pan, pinch zoom, tap select, tap ground to move, tap enemy to attack, double-tap for same class, long-press drag for box select; mouse and keyboard mapping | new |
| 3.2 | Layout inside safe areas: command card under the right thumb, control groups under the left, money and energy always on top, tappable minimap | [build/05](target/learnings/build/05-economy-recipe.md) recipe step 6 |
| 3.3 | Build flow: ghost with green / red cells, radius ring, confirm and cancel; walls drawn as a dragged line | [gameplay/03](target/learnings/gameplay/03-building-and-training.md) |
| 3.4 | Production steppers with visible queue and rally flag; research tree panel | [gameplay/03](target/learnings/gameplay/03-building-and-training.md), [gameplay/08](target/learnings/gameplay/08-research-effects.md) |
| 3.5 | Feel: haptics, attack-move toggle, idle-unit button, under-attack alert with jump, terrain marker on the selection ring, pause, autosave checkpoints | [gameplay/10](target/learnings/gameplay/10-ranks-score-difficulty.md) |
| 3.6 | Story presentation: briefing screen, in-mission dialogue with portraits, objectives panel | [gameplay/12](target/learnings/gameplay/12-mission-scripting.md) |

**Done when:** a full mission can be finished on a phone using only thumbs,
with every touch target at least 48 dp.

## Phase 4: Content

| # | Piece | Built on |
|---|---|---|
| 4.1 | Class table tuned and checked by a headless duel matrix; party traits kept inside the 10% cap by the validator | Method from [gameplay/05](target/learnings/gameplay/05-damage.md) |
| 4.2 | Map pipeline: ground, walkability mask, terrain types and decor as separate data; an in-engine editor scene | [data-formats/05](target/learnings/04-data-formats/05-terrain-m-files.md) |
| 4.3 | Theatre one, Ukraine: a NATO campaign and a Russian campaign of about six missions each, sharing maps where the story allows; tech unlocked per mission; score and ranks | [gameplay/09](target/learnings/gameplay/09-tech-availability.md), [gameplay/10](target/learnings/gameplay/10-ranks-score-difficulty.md) |
| 4.4 | Skirmish: 4 to 6 symmetric maps for two to four sides, AI levels, start settings | [gameplay/11](target/learnings/gameplay/11-enemy-ai.md) |
| 4.5 | Story production: briefings, dialogue, portraits and voice lines for both campaigns | Story bible from 0.4 |
| 4.6 | "Add a party" guide, proven by adding a third test party with no change to rules code | [build/04](target/learnings/build/04-put-your-numbers-in-tables.md) |

**Done when:** both campaigns can be played start to finish, a skirmish can
be won and lost against each AI level, and the third test party loads and
plays.

## Phase 5: Polish and ship

| # | Piece |
|---|---|
| 5.1 | Performance budget on a mid-range Android phone, with quality tiers |
| 5.2 | Save / load, settings, string tables for languages ([build/04](target/learnings/build/04-put-your-numbers-in-tables.md)), colour-blind team colours |
| 5.3 | Playtest loop: mission length and loss stats feed table tuning |
| 5.4 | Store readiness: content review against the guidelines, age rating, store policy check |
| 5.5 | Android export first, then desktop and iOS |

**Done when:** a signed Android build holds the frame budget through the
largest mission and passes the content review.

## Risks

| Risk | What is known | Mitigation |
|---|---|---|
| App store review of a game about a current conflict | Google Play's sensitive events policy names conflicts and bars apps that exploit or are insensitive to them, with an exception for content of educational, documentary, scientific or artistic value. Apple's guideline on real entities as game enemies still has to be read against this design. | Content guidelines above; party names and markings live in data packs, so presentation can be adjusted without touching rules |
| Public reception | The setting is a war that is still being fought | Fictional premise and characters; no real events staged |
| Name clash | A quick web search found no game called exactly War Within Us. Close titles exist: *The War Within* (a World of Warcraft expansion and a small indie game) and *This War of Mine*. That search is not a trademark clearance. | Proper search before any store listing |
| Code-built models fall short of the bar | They give a stylised look only | Turntable review per model; any that fall short are replaced with authored glTF models through the same interface |
| The game works but is not gripping | The most likely way this project ends up mediocre | Milestone B blocks everything after it; the symptom table in [The bar](#the-bar) reopens pieces |
| Touch feel and frame rate cannot be judged in the cloud environment | They need a real phone | An APK for the owner's Android phone at the end of every milestone and every control or visual piece |

## Name

**War Within Us**, chosen by the owner.

The first theatre carries its own title, working name *Black Soil*, so later
theatres can be added under the same game name. An earlier working name,
Sinews of War, is retired.

## Open questions

| # | Question | Assumed until answered |
|---|---|---|
| 1 | What is Ukraine's role: the location only, an allied force in the story, or a playable party later? | Location, with Ukrainian forces present in the story |
| 2 | Real equipment designations, or invented designations on looks inspired by each nation's design school? | Invented designations |
| 3 | Real town and city names, or a real region with fictional towns? | Fictional towns |
| 4 | How different may parties be? | Traits within 10%, same classes for all |
| 5 | Where does music come from? Sound effects can be synthesised in code. | CC0 tracks |
| 6 | What is the oldest phone to support, and which phone is the test device? | A 2021 mid-range Android |
