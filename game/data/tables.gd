class_name Tables
extends RefCounted
## Every balance number in the game. The rules in sim/ read these tables and
## hold no numbers of their own. All values are integers; time is in ticks
## (10 per second) and distance is in cells.

const TICKS_PER_SEC := 10

# --- Economy -----------------------------------------------------------------
const PAYOUT_TICKS := 100        ## Income lands this often.
const PAYOUT_BASE := 100         ## First command post pays this much.
const PAYOUT_FALLOFF_PCT := 65   ## Each further post pays this share of the one before.
const MONEY_CAP := 20000
## Share of a destroyed enemy's price paid to the killer. Taking the fight
## to the enemy pays better than waiting for it: a kill made within
## DEFEND_RADIUS of your own High Command pays the defending rate, a kill
## anywhere else the attacking rate, and a destroyed building pays most.
const BOUNTY_DEFEND_PCT := 10
const BOUNTY_ATTACK_PCT := 25
const BOUNTY_BUILDING_PCT := 40
const DEFEND_RADIUS := 18
const START_MONEY := 600
const HQ_POWER := 2              ## Energy a command post supplies on its own.
const PLANT_POWER := 5           ## Energy a power plant supplies.
const SELL_REFUND_PCT := 50
const WALL_UNDER_REFUND_PCT := 50  ## Walls a building is placed over pay back this much.
const MOVE_PCT := 50               ## Moving a building costs this much of its price...
const MOVE_HEAD_PCT := 50          ## ...and it goes up this far along at the new site.
const RESTORE_PCT := 70            ## Rebuilding a ruin costs this much of the price...
const RESTORE_HEAD_PCT := 30       ## ...and starts this far along (so 70% of the time).
const RUIN_TICKS := 1200           ## How long a destroyed building's ruin can be rebuilt.
const UNIT_CAP := 60             ## Units a High Command alone can field.
const POST_UNIT_CAP := 25        ## Each Command Post adds this many.
const UNIT_CAP_MAX := 140        ## However many posts there are.
const POST_BUILD_RADIUS := 9     ## Buildings may stand this close to a Command Post.
const POST_REACH := 22           ## A new Command Post must be this close to the High Command or another post.
const WALL_LINE_MAX := 48       ## Most wall sections one dragged line may place.
const QUEUE_CAP := 20            ## Items waiting in one building. Every building has its own queue.
const BUILD_RADIUS := 12         ## A new building must be this close to your High Command.
const SITE_EXTRA_DAMAGE_PCT := 50 ## A building still going up takes this much more damage.
const BUILDING_ARMOUR := 6
const REPAIR_RADIUS := 4
const REPAIR_TICKS := 10         ## A repair depot heals this often...
const REPAIR_PCT := 4            ## ...by this share of full health.
const WRECK_TICKS := 200          ## A destroyed vehicle blocks its cell to other vehicles this long. The wreck is drawn for exactly as long.
const BODY_SECONDS := 12         ## How long a fallen soldier stays on the ground before it has faded away.
const LEASH := 7                 ## Idle units chase this far from their post.

# --- Intelligence ------------------------------------------------------------
## How long a sighting takes to lose all confidence, in ticks.
const INTEL_UNIT_LIFE := 1800    ## Units move: a sighting is worthless after 3 minutes.
const INTEL_BLD_LIFE := 6000     ## Buildings stay put: 10 minutes...
const INTEL_BLD_FLOOR := 30      ## ...and never fall below this confidence.
const INTEL_TECH_LIFE := 4800    ## A look at their upgrades is current for 8 minutes.

# --- Kinds -------------------------------------------------------------------
const KIND_INF := 0
const KIND_VEH := 1
const KIND_BLD := 2

# --- Terrain -----------------------------------------------------------------
const T_GRASS := 0
const T_ROAD := 1
const T_WOODS := 2
const T_MUD := 3
const T_WATER := 4
const T_FORD := 5
const T_RUBBLE := 6
const T_ROCK := 7
const T_BRIDGE := 8

## inf / veh: extra ticks per cell for that kind, or -1 when blocked.
## armour: bonus for infantry standing there. conceal: infantry there are
## spotted from this many cells closer. build: buildings may stand there.
const TERRAIN: Array[Dictionary] = [
	{"name": "Open ground", "blocks": 0, "inf": 0, "veh": 0, "armour": 0, "conceal": 0, "build": true},
	{"name": "Road", "blocks": 0, "inf": 0, "veh": 0,"armour": 0, "conceal": 0, "build": true},
	{"name": "Woods", "blocks": 1, "inf": 1, "veh": 2, "armour": 1, "conceal": 2, "build": false},
	{"name": "Mud", "blocks": 0, "inf": 1, "veh": 2, "armour": 0, "conceal": 0, "build": true},
	{"name": "Water", "blocks": 0, "inf": -1, "veh": -1, "armour": 0, "conceal": 0, "build": false},
	{"name": "Ford", "blocks": 0, "inf": 3, "veh": 2, "armour": 0, "conceal": 0, "build": false},
	{"name": "Ruins", "blocks": 1, "inf": 1, "veh": 1, "armour": 1, "conceal": 0, "build": false},
	{"name": "Rock", "blocks": 1, "inf": -1, "veh": -1, "armour": 0, "conceal": 0, "build": false},
	{"name": "Bridge", "blocks": 0, "inf": 0, "veh": 0, "armour": 0, "conceal": 0, "build": false}
]
## Roads make vehicles one tick per cell faster. Kept apart from the table
## above because -1 there means blocked.
const ROAD_VEH_BONUS := 1   ## Path cost only: vehicles prefer roads when choosing a way.
## Move speed: a unit's "period" is tenths of a tick per cell. Rifleman 70
## (1.4 cells a second) is foot speed; vehicles are set as multiples of it:
## tank 0.98x, fighting vehicle 1.12x, scout car 1.54x (the fastest), rocket
## artillery 0.84x (all 30% down from the first cut). Roads and bridges speed everyone up by the same share, so
## those ratios hold on any ground.
const ROAD_SPEED_PCT := 85     ## Period on a road, as a share of off it.
const HIGH_GROUND_SIGHT := 1
const HIGH_GROUND_RANGE := 1
## Line of sight. Looking through a cell of cover costs its "blocks" value,
## looking up at higher ground costs LOS_UPHILL per cell, and a cell is seen
## only while the cost of the cells before it is below LOS_BUDGET. So a
## unit sees one or two cells into a wood and nothing beyond it, and only
## the rim of a hill it stands below. From high ground you see over cover
## on the low ground.
const LOS_BUDGET := 2
const LOS_UPHILL := 2

# --- Weapons -----------------------------------------------------------------
const P_BULLET := 0   ## Locked on its target, cannot miss.
const P_SHELL := 1    ## Lands on a cell, hurts the cells around it.
const P_ROCKET := 2   ## Slow arcing shell.
const P_MISSILE := 3  ## Locked, single target, visible flight.

const W_RIFLE := 0
const W_LAUNCHER := 1
const W_LONG_RIFLE := 2
const W_MG := 3
const W_AUTOCANNON := 4
const W_CANNON := 5
const W_ROCKETS := 6
const W_BUNKER_MG := 7
const W_AT_GUN := 8

## soft / hard: damage against infantry / against vehicles and buildings.
## speed: tenths of a cell per tick. splash: share of damage dealt to the
## eight cells around the landing cell. salvo: shots per reload. scatter:
## how far a shot may land from its aim point.
const WEAPONS: Array[Dictionary] = [
	{"name": "Rifles", "soft": 5, "hard": 3, "range": 4, "min": 0, "reload": 6, "proj": P_BULLET, "speed": 30, "splash": 0, "salvo": 1, "scatter": 0},
	{"name": "Launcher", "soft": 8, "hard": 34, "range": 5, "min": 0, "reload": 30, "proj": P_MISSILE, "speed": 9, "splash": 0, "salvo": 1, "scatter": 0},
	{"name": "Long rifle", "soft": 34, "hard": 2, "range": 8, "min": 0, "reload": 32, "proj": P_BULLET, "speed": 40, "splash": 0, "salvo": 1, "scatter": 0},
	{"name": "Machine gun", "soft": 6, "hard": 3, "range": 4, "min": 0, "reload": 3, "proj": P_BULLET, "speed": 30, "splash": 0, "salvo": 1, "scatter": 0},
	{"name": "Autocannon", "soft": 9, "hard": 13, "range": 5, "min": 0, "reload": 6, "proj": P_BULLET, "speed": 30, "splash": 0, "salvo": 1, "scatter": 0},
	{"name": "Cannon", "soft": 16, "hard": 44, "range": 6, "min": 0, "reload": 24, "proj": P_SHELL, "speed": 14, "splash": 33, "salvo": 1, "scatter": 0},
	{"name": "Rocket salvo", "soft": 22, "hard": 26, "range": 11, "min": 3, "reload": 60, "proj": P_ROCKET, "speed": 6, "splash": 50, "salvo": 4, "scatter": 1},
	{"name": "Bunker gun", "soft": 8, "hard": 4, "range": 6, "min": 0, "reload": 3, "proj": P_BULLET, "speed": 30, "splash": 0, "salvo": 1, "scatter": 0},
	{"name": "Anti-tank gun", "soft": 10, "hard": 50, "range": 7, "min": 0, "reload": 22, "proj": P_SHELL, "speed": 16, "splash": 25, "salvo": 1, "scatter": 0}
]

# --- Unit classes ------------------------------------------------------------
const U_RIFLES := 0
const U_ROCKETS := 1
const U_MARKSMEN := 2
const U_SCOUT := 3
const U_IFV := 4
const U_TANK := 5
const U_ARTY := 6
## What every side starts a battle with, in front of its High Command:
## a mixed company, so the opening is a fight and not a wait.
const START_ARMY: Array[int] = [U_RIFLES, U_RIFLES, U_RIFLES, U_RIFLES, U_RIFLES, U_ROCKETS, U_ROCKETS, U_ROCKETS,
	U_MARKSMEN, U_SCOUT, U_IFV, U_TANK]

## period: ticks to cross one cell of open ground. time: ticks to train.
## deploy: ticks it must stand still before it can fire, and to pack up.
## crush: runs over enemy infantry in its path.
## at / needs: the building that trains it and one more that must exist.
## Marksmen and Rocket Artillery also need research (Tables.unlock_of).
const UNITS: Array[Dictionary] = [
	{"key": "rifles", "short": "Rifleman", "name": "Rifleman", "role": "One soldier with a rifle. Cheap, good against infantry.", "kind": KIND_INF, "cost": 22, "time": 30, "hp": 30, "armour": 0, "period": 70, "sight": 6, "weapon": W_RIFLE, "at": 2, "needs": -1, "deploy": 0, "crush": false},
	{"key": "rockets", "short": "Rocket", "name": "Rocket Soldier", "role": "One soldier with a launcher. Kills vehicles.", "kind": KIND_INF, "cost": 40, "time": 45, "hp": 26, "armour": 0, "period": 80, "sight": 6, "weapon": W_LAUNCHER, "at": 2, "needs": -1, "deploy": 0, "crush": false},
	{"key": "marksmen", "short": "Marksman", "name": "Marksman", "role": "One soldier with a long rifle. Sees far, picks off infantry.", "kind": KIND_INF, "cost": 50, "time": 55, "hp": 22, "armour": 0, "period": 70, "sight": 9, "weapon": W_LONG_RIFLE, "at": 2, "needs": -1, "deploy": 0, "crush": false},
	{"key": "scout", "short": "Scout Car", "name": "Scout Car", "role": "Fast eyes. Shreds infantry, dies to guns.", "kind": KIND_VEH, "cost": 110, "time": 70, "hp": 100, "armour": 1, "period": 46, "sight": 8, "weapon": W_MG, "at": 3, "needs": -1, "deploy": 0, "crush": false},
	{"key": "ifv", "short": "IFV", "name": "Fighting Vehicle", "role": "All-rounder with an autocannon.", "kind": KIND_VEH, "cost": 210, "time": 100, "hp": 170, "armour": 2, "period": 63, "sight": 6, "weapon": W_AUTOCANNON, "at": 3, "needs": -1, "deploy": 0, "crush": false},
	{"key": "tank", "short": "Tank", "name": "Battle Tank", "role": "Heavy armour. Breaks vehicles and buildings, crushes infantry.", "kind": KIND_VEH, "cost": 340, "time": 150, "hp": 300, "armour": 4, "period": 71, "sight": 6, "weapon": W_CANNON, "at": 3, "needs": -1, "deploy": 0, "crush": true},
	{"key": "arty", "short": "Artillery", "name": "Rocket Artillery", "role": "Long-range salvos. Must stop and deploy to fire.", "kind": KIND_VEH, "cost": 380, "time": 170, "hp": 110, "armour": 1, "period": 83, "sight": 5, "weapon": W_ROCKETS, "at": 3, "needs": -1, "deploy": 20, "crush": false}
]

# --- Buildings ---------------------------------------------------------------
const B_HQ := 0
const B_POWER := 1
const B_BARRACKS := 2
const B_WORKS := 3
const B_LAB := 4
const B_BUNKER := 5
const B_TURRET := 6
const B_DEPOT := 7
const B_WALL := 8
const B_TOWER := 9
const B_POST := 10

## size: footprint side in cells. energy: draw from the power budget.
## buildable: false for buildings that only come with the map.
## tall: its view ignores line of sight.
## needs: a finished building of this type must exist first.
## per_centre: how many of it the High Command allows; each finished
## Command Post adds half as many again, rounded down (World.building_cap);
## 0 for no limit. The limit makes a growing army push out and take ground
## instead of piling up at home, and caps how far a base can creep.
const BUILDINGS: Array[Dictionary] = [
	{"key": "hq", "per_centre": 0, "short": "Command", "buildable": false, "name": "High Command", "role": "Pays income and sets where you may build. Lose it and the battle is lost.", "cost": 600, "time": 400, "hp": 700, "size": 3, "energy": 0, "sight": 7, "weapon": -1, "needs": -1},
	{"key": "power", "per_centre": 0, "buildable": true, "short": "Power", "name": "Power Plant", "role": "Supplies energy to other buildings.", "cost": 200, "time": 150, "hp": 300, "size": 2, "energy": 0, "sight": 4, "weapon": -1, "needs": -1},
	{"key": "barracks", "per_centre": 4, "buildable": true, "short": "Barracks", "name": "Barracks", "role": "Trains infantry.", "cost": 250, "time": 180, "hp": 380, "size": 2, "energy": 1, "sight": 4, "weapon": -1, "needs": -1},
	{"key": "works", "per_centre": 2, "buildable": true, "short": "Factory", "name": "Armour Factory", "role": "Builds scout cars, fighting vehicles, tanks and rocket artillery.", "cost": 450, "time": 280, "hp": 480, "size": 3, "energy": 2, "sight": 4, "weapon": -1, "needs": 2},
	{"key": "lab", "per_centre": 1, "buildable": true, "short": "Lab", "name": "Research Lab", "role": "Researches upgrades and new weapons, one project at a time.", "cost": 350, "time": 250, "hp": 300, "size": 2, "energy": 2, "sight": 4, "weapon": -1, "needs": 2},
	{"key": "bunker", "per_centre": 10, "buildable": true, "short": "Bunker", "name": "Gun Bunker", "role": "Defence against infantry.", "cost": 180, "time": 120, "hp": 360, "size": 1, "energy": 1, "sight": 7, "weapon": W_BUNKER_MG, "needs": 2},
	{"key": "turret", "per_centre": 6, "buildable": true, "short": "AT Gun", "name": "Anti-Tank Gun", "role": "Defence against vehicles.", "cost": 260, "time": 150, "hp": 320, "size": 1, "energy": 1, "sight": 8, "weapon": W_AT_GUN, "needs": 3},
	{"key": "depot", "per_centre": 0, "buildable": false, "short": "Repair", "name": "Repair Depot", "role": "Retired: units heal through research (Field Medics, Field Workshops).", "cost": 220, "time": 150, "hp": 280, "size": 2, "energy": 1, "sight": 4, "weapon": -1, "needs": 3},
	{"key": "wall", "per_centre": 0, "buildable": true, "short": "Wall", "name": "Wall", "role": "Drag across the ground to draw a wall line. Panels join up with their neighbours. No energy, no view of its own. Shrugs off rifles; heavy guns break it.", "cost": 25, "time": 10, "hp": 260, "size": 1, "energy": 0, "sight": 0, "weapon": -1, "needs": 2},
	{"key": "tower", "per_centre": 0, "buildable": true, "short": "Tower", "name": "Watchtower", "role": "Sees far, and over woods, rocks and hills. Spots ambushes before they spring.", "cost": 150, "time": 100, "hp": 200, "size": 1, "energy": 1, "sight": 12, "weapon": -1, "needs": -1, "tall": true},
	{"key": "post", "per_centre": 1, "buildable": true, "short": "Command", "name": "Command Post", "role": "Extends where you may build and raises your unit limit. Lose it and you lose both. It is not your High Command: losing it does not lose the battle.", "cost": 450, "time": 300, "hp": 550, "size": 2, "energy": 1, "sight": 6, "weapon": -1, "needs": 2}
]

# --- Research ----------------------------------------------------------------
## Each item edits the per-side modifier row below, and some unlock a unit.
## Nothing else. Modelled on the original's lab: one project at a time, a
## few unlocks, short prerequisite chains and effects big enough to feel.
## cat: what an enemy must look at to learn you have it (see sim/intel.gd):
## inf, veh, def (guns), bld (any building) or eco (only your Research Lab).
## group: the page of the research list it sits on (RESEARCH_GROUPS); the
## list shows each page in table order, so a chain reads left to right.
## unlock: the unit class it makes trainable, or -1.
## scales: what the item re-equips, for the upgrade economics: "inf" every
## infantry unit, "veh" every vehicle, "arty" rocket artillery, "wall" every
## wall section, "" nothing (a standard upgrade, fixed price). Once such an
## upgrade is done, new ones of that kind cost a little more (the
## surcharge). Its research costs SCALED_DISCOUNT less than its list price,
## plus half the surcharge for every one you already have, since those are
## re-equipped too. So upgrading a big army or a long wall costs more, and
## when to research becomes a decision of its own.
const M_INF_ARMOUR := 0
const M_INF_RANGE := 1
const M_INF_SIGHT := 2
const M_INF_REGEN := 3
const M_VEH_ARMOUR := 4
const M_VEH_RELOAD_PCT := 5
const M_VEH_PERIOD := 6
const M_HEAVY_DMG_PCT := 7
const M_PAYOUT_PCT := 8
const M_BOUNTY_PCT := 9
const M_PLANT_POWER := 10
const M_BLD_ARMOUR := 11
const M_INF_DMG_PCT := 12
const M_INF_PERIOD := 13
const M_VEH_SIGHT := 14
const M_VEH_REGEN := 15
const M_BUILD_PCT := 16
const M_TRAIN_PCT := 17
const M_DEF_RANGE := 18
const M_DEF_RELOAD_PCT := 19
const M_INF_RELOAD_PCT := 20
const M_UNIT_CAP := 21
const M_ASSEMBLY_PCT := 22
const M_WALL_HP_PCT := 23
const M_BUILD_RADIUS := 24
const M_ARTY_RANGE := 25
const M_ARTY_DMG_PCT := 26
const M_COUNT := 27

const MOD_TEXT: Array[String] = [
	"Infantry armour %+d", "Infantry range %+d", "Infantry sight %+d", "Infantry heal %d health every 2 s",
	"Vehicle armour %+d", "Vehicle reload time %+d%%", "Vehicles faster (%+d tenths of a tick per cell)", "Cannon and rocket damage %+d%%",
	"Income %+d%%", "Kill bounty %+d%%", "Each power plant %+d energy", "Building armour %+d",
	"Infantry damage %+d%%", "Infantry faster (%+d tenths of a tick per cell)", "Vehicle sight %+d", "Vehicles repair %d health every 2 s",
	"Construction %d%% faster", "Infantry training %d%% faster", "Defence range %+d", "Defence reload time %+d%%",
	"Infantry reload time %+d%%", "Unit limit %+d", "Vehicle production %d%% faster", "Walls take %d%% more punishment",
	"Build area %+d cells", "Artillery range %+d", "Artillery damage %+d%%"
]

const UPGRADE_SURCHARGE_PCT := 5   ## A unit costs this share of its price more per upgrade it carries.
const WALL_SURCHARGE := 10         ## An upgraded wall section costs this much more.
const SCALED_DISCOUNT := 100       ## Scaling research costs this much below its list price.

## The pages of the research list.
const RESEARCH_GROUPS: Array[Dictionary] = [
	{"name": "Infantry", "icon": "@inf"},
	{"name": "Armour", "icon": "@veh"},
	{"name": "Command", "icon": "@flask"},
	{"name": "Defence", "icon": "@def"},
	{"name": "Economy", "icon": "@coin"},
]

const RESEARCH: Array[Dictionary] = [
	{"key": "vests", "scales": "inf", "group": 0, "cat": "inf", "name": "Body Armour", "cost": 300, "time": 360, "needs": -1, "unlock": -1, "fx": {M_INF_ARMOUR: 2}},
	{"key": "medics", "scales": "inf", "group": 0, "cat": "inf", "name": "Field Medics", "cost": 250, "time": 360, "needs": 0, "unlock": -1, "fx": {M_INF_REGEN: 2}},
	{"key": "drills", "scales": "inf", "group": 0, "cat": "inf", "name": "Rapid Fire Drills", "cost": 300, "time": 360, "needs": -1, "unlock": -1, "fx": {M_INF_RELOAD_PCT: -30}},
	{"key": "ap", "scales": "inf", "group": 0, "cat": "inf", "name": "AP Rounds", "cost": 350, "time": 360, "needs": -1, "unlock": -1, "fx": {M_INF_DMG_PCT: 30}},
	{"key": "optics", "scales": "inf", "group": 0, "cat": "inf", "name": "Optics", "cost": 300, "time": 360, "needs": -1, "unlock": -1, "fx": {M_INF_RANGE: 1, M_INF_SIGHT: 1}},
	{"key": "engines", "scales": "veh", "group": 1, "cat": "veh", "name": "Tuned Engines", "cost": 400, "time": 360, "needs": -1, "unlock": -1, "fx": {M_VEH_PERIOD: -7}},
	{"key": "plating", "scales": "veh", "group": 1, "cat": "veh", "name": "Composite Plating", "cost": 450, "time": 420, "needs": 5, "unlock": -1, "fx": {M_VEH_ARMOUR: 2}},
	{"key": "workshops", "scales": "veh", "group": 1, "cat": "veh", "name": "Field Workshops", "cost": 350, "time": 360, "needs": 5, "unlock": -1, "fx": {M_VEH_REGEN: 3}},
	{"key": "loaders", "scales": "veh", "group": 1, "cat": "veh", "name": "Autoloaders", "cost": 450, "time": 420, "needs": 5, "unlock": -1, "fx": {M_VEH_RELOAD_PCT: -25}},
	{"key": "shells", "scales": "veh", "group": 1, "cat": "veh", "name": "Heavy Shells", "cost": 500, "time": 480, "needs": -1, "unlock": -1, "fx": {M_HEAVY_DMG_PCT: 25}},
	{"key": "marksman", "scales": "", "group": 2, "cat": "inf", "name": "Marksman School", "cost": 350, "time": 360, "needs": -1, "unlock": U_MARKSMEN, "fx": {}},
	{"key": "artillery", "scales": "", "group": 2, "cat": "veh", "name": "Rocket Artillery", "cost": 700, "time": 540, "needs": -1, "unlock": U_ARTY, "fx": {}},
	{"key": "rails", "scales": "arty", "group": 2, "cat": "veh", "name": "Extended Rails", "cost": 600, "time": 480, "needs": 11, "unlock": -1, "fx": {M_ARTY_RANGE: 2, M_ARTY_DMG_PCT: 30}},
	{"key": "signals", "scales": "", "group": 2, "cat": "bld", "name": "Signal Network", "cost": 500, "time": 420, "needs": -1, "unlock": -1, "fx": {M_BUILD_RADIUS: 3}},
	{"key": "prefab", "scales": "", "group": 2, "cat": "eco", "name": "Prefab Construction", "cost": 300, "time": 300, "needs": -1, "unlock": -1, "fx": {M_BUILD_PCT: 30}},
	{"key": "concrete", "scales": "", "group": 3, "cat": "bld", "name": "Reinforced Concrete", "cost": 400, "time": 360, "needs": -1, "unlock": -1, "fx": {M_BLD_ARMOUR: 2}},
	{"key": "walls", "scales": "wall", "group": 3, "cat": "bld", "name": "Composite Walls", "cost": 250, "time": 300, "needs": -1, "unlock": -1, "fx": {M_WALL_HP_PCT: 100}},
	{"key": "rangefinders", "scales": "", "group": 3, "cat": "def", "name": "Rangefinders", "cost": 350, "time": 360, "needs": -1, "unlock": -1, "fx": {M_DEF_RANGE: 1}},
	{"key": "belts", "scales": "", "group": 3, "cat": "def", "name": "Belt Feeds", "cost": 400, "time": 360, "needs": 17, "unlock": -1, "fx": {M_DEF_RELOAD_PCT: -25}},
	{"key": "grid", "scales": "", "group": 4, "cat": "eco", "name": "Grid Upgrade", "cost": 300, "time": 300, "needs": -1, "unlock": -1, "fx": {M_PLANT_POWER: 2}},
	{"key": "contracts", "scales": "", "group": 4, "cat": "eco", "name": "Supply Contracts", "cost": 500, "time": 420, "needs": -1, "unlock": -1, "fx": {M_PAYOUT_PCT: 20}},
	{"key": "salvage", "scales": "", "group": 4, "cat": "eco", "name": "Battlefield Salvage", "cost": 600, "time": 480, "needs": -1, "unlock": -1, "fx": {M_BOUNTY_PCT: 50}},
	{"key": "drill", "scales": "", "group": 4, "cat": "eco", "name": "Drill Sergeants", "cost": 300, "time": 300, "needs": -1, "unlock": -1, "fx": {M_TRAIN_PCT: 30}},
	{"key": "assembly", "scales": "", "group": 4, "cat": "eco", "name": "Assembly Lines", "cost": 350, "time": 360, "needs": -1, "unlock": -1, "fx": {M_ASSEMBLY_PCT: 30}}
]

## The BUILD list in the order a new commander needs things: power first,
## then soldiers and a gun to guard them, then vehicles and their counter,
## then research, eyes, walls and, last, forward command posts.
const BUILD_ORDER: Array[int] = [B_POWER, B_BARRACKS, B_BUNKER, B_WORKS, B_TURRET, B_LAB, B_TOWER, B_WALL, B_POST]


## Index of a research item by its key, or -1.
static func res(key: String) -> int:
	for i in RESEARCH.size():
		if String(RESEARCH[i]["key"]) == key:
			return i
	return -1


## Index of a building type by its key, or -1.
static func bld(key: String) -> int:
	for i in BUILDINGS.size():
		if String(BUILDINGS[i]["key"]) == key:
			return i
	return -1


## Index of a unit class by its key, or -1.
static func unit(key: String) -> int:
	for i in UNITS.size():
		if String(UNITS[i]["key"]) == key:
			return i
	return -1


## The research item that unlocks a unit class, or -1 if it needs none.
static func unlock_of(cls: int) -> int:
	for i in RESEARCH.size():
		if int(RESEARCH[i]["unlock"]) == cls:
			return i
	return -1

# --- Opponent levels ---------------------------------------------------------
## Every level thinks the same way and obeys the same fog of war. What
## changes is stated openly on the setup screen. income, player_income and
## player_start set the economy of each side at that level. think: ticks between
## decisions. damage: share of normal weapon damage its forces deal.
## production: how fast its barracks and factories turn out units, in percent.
## tempo: least ticks between offensives. force: share of the full strike
## size it waits for before a main attack.
const AI_LEVELS: Array[Dictionary] = [
	{"name": "Recruit", "think": 20, "damage": 65, "production": 50, "tempo": 700, "force": 70, "income": 80, "player_income": 120, "player_start": 900,
		"note": "Same cunning. Its weapons do 65% damage, it trains units at half speed, earns 80% income and attacks less often. You earn 120% and start with 900."},
	{"name": "Normal", "think": 15, "damage": 85, "production": 75, "tempo": 420, "force": 85, "income": 100, "player_income": 100, "player_start": 600,
		"note": "Same cunning. Its weapons do 85% damage, it trains units at 75% speed and attacks at a steady pace. Equal income; you start with 600."},
	{"name": "Veteran", "think": 10, "damage": 100, "production": 100, "tempo": 260, "force": 100, "income": 120, "player_income": 90, "player_start": 500,
		"note": "Full damage, full-size strikes, no pauses. It earns 120% income; you earn 90% and start with 500."}
]


## The one damage rule. Heavy hits lose 10% per armour point, light hits
## lose one point per armour point, and a hit always does at least 1.
static func damage(raw: int, armour: int) -> int:
	var a: int = clampi(armour, 0, 9)
	var d: int
	if raw >= 10:
		d = raw * (10 - a) / 10
	else:
		d = raw - a
	return maxi(d, 1)


## Research text is written from the numbers, so it cannot drift from them.
static func research_text(r: int) -> String:
	var parts: PackedStringArray = []
	var fx: Dictionary = RESEARCH[r]["fx"]
	for key: int in fx:
		parts.append(MOD_TEXT[key] % int(fx[key]))
	return ". ".join(parts)


## Checks every table. Returns a list of problems, empty when all is well.
static func validate() -> PackedStringArray:
	var bad: PackedStringArray = []
	for i in UNITS.size():
		var u: Dictionary = UNITS[i]
		if int(u["cost"]) <= 0 or int(u["hp"]) <= 0 or int(u["period"]) <= 0 or int(u["time"]) <= 0:
			bad.append("unit %s has a non-positive number" % u["key"])
		if int(u["weapon"]) < 0 or int(u["weapon"]) >= WEAPONS.size():
			bad.append("unit %s has no weapon" % u["key"])
		if int(u["at"]) < 0 or int(u["at"]) >= BUILDINGS.size():
			bad.append("unit %s has no trainer" % u["key"])
	for i in BUILDINGS.size():
		var b: Dictionary = BUILDINGS[i]
		if int(b["cost"]) <= 0 or int(b["hp"]) <= 0 or int(b["size"]) < 1 or int(b["size"]) > 3:
			bad.append("building %s has a bad number" % b["key"])
		if int(b["energy"]) < 0 or int(b["energy"]) > 3:
			bad.append("building %s energy must be 0 to 3" % b["key"])
		if int(b["needs"]) >= i:
			bad.append("building %s needs a later building" % b["key"])
	for i in WEAPONS.size():
		var wp: Dictionary = WEAPONS[i]
		if int(wp["reload"]) <= 0 or int(wp["range"]) <= int(wp["min"]) or int(wp["speed"]) <= 0:
			bad.append("weapon %s has a bad number" % wp["name"])
	for i in RESEARCH.size():
		var r: Dictionary = RESEARCH[i]
		if int(r["needs"]) >= i:
			bad.append("research %s needs a later item" % r["key"])
		for key: int in r["fx"]:
			if key < 0 or key >= M_COUNT:
				bad.append("research %s edits an unknown modifier" % r["key"])
		if int(r["group"]) < 0 or int(r["group"]) >= RESEARCH_GROUPS.size():
			bad.append("research %s is on no page" % r["key"])
		if int(r["unlock"]) >= UNITS.size():
			bad.append("research %s unlocks an unknown unit" % r["key"])
	for g in RESEARCH_GROUPS.size():
		var n := 0
		for r: Dictionary in RESEARCH:
			if int(r["group"]) == g:
				n += 1
		if n > 5:
			bad.append("research page %s has more than five items" % RESEARCH_GROUPS[g]["name"])
	for t in BUILD_ORDER:
		if not BUILDINGS[t]["buildable"]:
			bad.append("build list holds %s, which cannot be built" % BUILDINGS[t]["key"])
	if MOD_TEXT.size() != M_COUNT:
		bad.append("modifier text count")
	if TERRAIN.size() != T_BRIDGE + 1:
		bad.append("terrain table size")
	return bad
