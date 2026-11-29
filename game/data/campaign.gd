class_name Campaign
extends RefCounted
## The story campaign: every level in play order, what it is about, what it
## lets the player build and how it is scored. Data only. The scripts that
## run inside each level are in data/campaign_scripts.gd; sim/mission.gd
## runs them.
##
## The story is original to this game. Its shape (two short training
## levels, then a defence, a base assault, an infantry-only push, a strike
## with no base, an encirclement, a breakthrough and a final assault) is
## the classic progression of a strategy campaign.

const PREMISE := "Winter, 2031. For six years a ceasefire line has held across the Black Soil, a frontier province of farmland, rivers and wooded ridges. At 02:40 the lights go out: power, satellites, navigation, every screen in the province. In the dark, Colonel Severin Kade's brigade crosses the line. You command the covering force: a thin brigade, a few engineers and whatever you can build. Hold until the army arrives. Then take the Black Soil back."

## Who speaks on the radio. colour is the speaker's tag colour (hex).
const SPEAKERS := {
	"you": {"name": "Commander", "role": "Callsign ANVIL", "colour": "e8b04a"},
	"ortiz": {"name": "Maj. Lena Ortiz", "role": "Operations", "colour": "7fc4ff"},
	"okafor": {"name": "Lt. Sam Okafor", "role": "Engineers", "colour": "9be37a"},
	"wren": {"name": "Sgt. Ada Wren", "role": "Drone recon", "colour": "c9a6ff"},
	"voss": {"name": "Gen. Harlan Voss", "role": "Theatre Command", "colour": "d8d8d8"},
	"kade": {"name": "Col. Severin Kade", "role": "Enemy commander", "colour": "ff7a6a"},
}

## Score multiplier by opponent level (Recruit, Normal, Veteran), in percent.
const DIFFICULTY_SCORE_PCT: Array[int] = [60, 100, 150]

## Every level, in the order it is played and unlocked.
##
## id: save and record key. tutorial: a training level (skippable).
## chapter, title, place, when: shown on the level card and briefing.
## blurb: one line for the card. briefing: paragraphs for the briefing.
## objectives: what the briefing promises (the script sets the live ones).
## par: target time in seconds. Three stars at or under par, two within
## half as long again, one for any win. Time is the main measure.
## map: key for CampaignMaps.build(). build / units / research: what the
## player may use here (keys from Tables); "all" for everything. granted:
## research the player starts with. enemy_granted: the same for the enemy.
## money: the player's starting money on Normal. player_life: "hq" (lose
## when the High Command falls) or "all" (lose when nothing is left).
## enemy_life: "hq" (win when every enemy headquarters falls) or "script"
## (the script decides). ai: whether the enemy runs its own base and army.
## ai_tempo_pct: stretches the time between its offensives (100 = normal).
## lean: the interface starts bare and the script brings each piece in as
## it teaches it; ui lists the pieces on show from the start (keys in
## CampaignScripts). Training levels only: every mission shows everything.
const LEVELS: Array[Dictionary] = [
	{
		"id": "t1", "obj": "OBJ POST", "tutorial": true, "chapter": "Training 1", "title": "Boots on the Ground",
		"place": "Kesra crossroads", "when": "Night 1",
		"blurb": "Your forward platoon meets the first enemy scouts. Learn to move, look and fight.",
		"briefing": [
			"The Blackout took our maps, our drones and half our radios. What is left is a platoon at the Kesra crossroads and a lot of engine noise to the north.",
			"Major Ortiz will talk you through it: get your people moving, find the scouts and clear the road.",
		],
		"objectives": ["Move your platoon up the road", "Clear the enemy scouts from Kesra", "Destroy the forward post"],
		"par": 420, "map": "t1",
		"build": [], "units": ["rifles", "rockets", "ifv"], "research": [], "granted": [], "enemy_granted": [],
		"money": 0, "player_life": "all", "enemy_life": "script", "ai": false, "ai_tempo_pct": 100,
		"lean": true, "ui": [],
	},
	{
		"id": "t2", "obj": "OBJ BRIDGE", "tutorial": true, "chapter": "Training 2", "title": "Firebase Kilo",
		"place": "Hollow Field", "when": "Day 1",
		"blurb": "Lt. Okafor builds your first firebase: power, barracks, a bunker, and then company.",
		"briefing": [
			"Every fight from here on is paid for. Money arrives with each supply run; power keeps the lights, the guns and the barracks running.",
			"Lieutenant Okafor has the ground marked out at Hollow Field. Build the firebase, train a garrison and be ready: Kade's patrols are already testing the line.",
		],
		"objectives": ["Build a Power Plant", "Build a Barracks", "Train five soldiers", "Build a Gun Bunker", "Beat off the patrol"],
		"par": 480, "map": "t2",
		"build": ["power", "barracks", "bunker"], "units": ["rifles", "rockets"], "research": [], "granted": [], "enemy_granted": [],
		"money": 900, "player_life": "hq", "enemy_life": "script", "ai": false, "ai_tempo_pct": 100,
		"lean": true, "ui": ["minimap", "units", "sel_all", "sel_inf", "sel_veh", "objectives", "card", "move", "attack"],
	},
	{
		"id": "m1", "obj": "OBJ CAMP", "tutorial": false, "chapter": "Mission 1", "title": "The Blackout",
		"place": "Hollow Field", "when": "Night 1",
		"blurb": "Hold the firebase through the night, then burn Kade's staging camp at dawn.",
		"briefing": [
			"Kade is through the line in strength. He is not after the firebase: he is after the road behind it. If we fold, his armour is in our rear by morning.",
			"Hold Hollow Field until first light. Sergeant Wren's drone team is working its way in from the east with eyes on his staging camp. When she reports, we go and burn it.",
		],
		"objectives": ["Hold the firebase until dawn", "Bring Wren's team in", "Destroy the staging camp"],
		"par": 780, "map": "m1",
		"build": ["power", "barracks", "bunker", "wall", "tower"], "units": ["rifles", "rockets"], "research": [],
		"granted": [], "enemy_granted": [],
		"money": 700, "player_life": "hq", "enemy_life": "hq", "ai": true, "ai_tempo_pct": 170,
	},
	{
		"id": "m2", "obj": "OBJ MILL", "tutorial": false, "chapter": "Mission 2", "title": "Mill Town",
		"place": "Velno, on the Askel", "when": "Day 2",
		"blurb": "Kade has dug in at the old sugar mill. Build up, bring armour, and break it.",
		"briefing": [
			"Wren's drones found where Kade's fuel and shells come from: the sugar mill at Velno, on the far bank of the Askel.",
			"He has had a day to dig in, and Kade digs well. Bunkers on the bank, guns on the bridge, walls everywhere else. The Armour Factory and the Research Lab are yours now. Find his weak side and take the mill apart.",
		],
		"objectives": ["Build an Armour Factory", "Destroy the Velno headquarters"],
		"par": 1200, "map": "m2",
		"build": ["power", "barracks", "bunker", "works", "turret", "lab", "tower", "wall"],
		"units": ["rifles", "rockets", "scout", "ifv", "tank"],
		"research": ["vests", "medics", "drills", "ap", "optics", "concrete", "rangefinders", "grid", "contracts", "salvage", "drill"],
		"granted": [], "enemy_granted": [],
		"money": 900, "player_life": "hq", "enemy_life": "hq", "ai": true, "ai_tempo_pct": 140,
	},
	{
		"id": "m3", "obj": "OBJ HILL 412", "tutorial": false, "chapter": "Mission 3", "title": "The Dry Valley",
		"place": "Marek valley", "when": "Day 4",
		"blurb": "The bridges are down. Infantry only, up a long valley to Kade's relay station.",
		"briefing": [
			"Kade blew every bridge behind him. Our armour is stuck on the wrong side of the Askel for two days, and he knows it.",
			"His relay station on Hill 412, at the head of the Marek valley, is how he talks to his whole brigade. Take your infantry up the valley and knock it off the hill. Watch the high ground: he likes towers.",
		],
		"objectives": ["Destroy the relay station on Hill 412"],
		"par": 1200, "map": "m3",
		"build": ["power", "barracks", "bunker", "turret", "lab", "tower", "wall", "post"],
		"units": ["rifles", "rockets", "marksmen"],
		"research": ["vests", "medics", "drills", "ap", "optics", "marksman", "concrete", "walls", "rangefinders", "belts", "signals", "prefab", "grid", "contracts", "salvage", "drill"],
		"granted": ["vests"], "enemy_granted": ["vests"],
		"money": 800, "player_life": "hq", "enemy_life": "hq", "ai": true, "ai_tempo_pct": 130,
	},
	{
		"id": "m4", "obj": "OBJ BATTERY", "tutorial": false, "chapter": "Mission 4", "title": "Silent Battery",
		"place": "Brenn quarry", "when": "Day 6",
		"blurb": "Our artillery went quiet near the Brenn quarry. No base, no time: get in and take it back.",
		"briefing": [
			"Battery Seven went off the air at 04:12. Last message: tracks in the quarry, a lot of them.",
			"There is no time to build. You have the strike group already on the road. Kade has turned the quarry into an outpost; find a way in and destroy its command post before he can reinforce it.",
		],
		"objectives": ["Destroy the quarry command post"],
		"par": 540, "map": "m4",
		"build": [], "units": ["rifles", "rockets", "marksmen", "scout", "ifv", "tank", "arty"], "research": [],
		"granted": ["vests", "optics", "engines", "marksman", "ap", "artillery"], "enemy_granted": ["vests", "concrete"],
		"money": 0, "player_life": "all", "enemy_life": "hq", "ai": true, "ai_tempo_pct": 100,
	},
	{
		"id": "m5", "obj": "OBJ QUARRY", "tutorial": false, "chapter": "Mission 5", "title": "The Cauldron",
		"place": "Brenn quarry", "when": "Day 7",
		"blurb": "Kade closes in from three sides. Hold the quarry until the relief column arrives.",
		"briefing": [
			"We took the quarry and Kade took it personally. His columns are coming from the north, the west and the east at once.",
			"General Voss promises a relief column within the hour. He has promised before. Dig in, keep the power on, and hold until the column breaks through.",
		],
		"objectives": ["Hold the quarry until the relief column arrives", "Destroy the last attackers"],
		"par": 960, "map": "m5",
		"build": ["power", "barracks", "bunker", "works", "turret", "lab", "tower", "wall", "post"],
		"units": ["rifles", "rockets", "marksmen", "scout", "ifv", "tank"],
		"research": ["vests", "medics", "drills", "ap", "optics", "marksman", "engines", "plating", "workshops", "loaders", "shells", "concrete", "walls", "rangefinders", "belts", "signals", "prefab", "grid", "contracts", "salvage", "drill", "assembly"],
		"granted": ["vests", "medics", "engines", "marksman", "plating"], "enemy_granted": ["vests", "engines"],
		"money": 1500, "player_life": "hq", "enemy_life": "script", "ai": false, "ai_tempo_pct": 100,
	},
	{
		"id": "m6", "obj": "OBJ IRON GATE", "tutorial": false, "chapter": "Mission 6", "title": "The Iron Gate",
		"place": "Iron Gate pass, Tarn hills", "when": "Day 10",
		"blurb": "Rocket artillery arrives. Break the fortified gorge that guards Kade's heartland.",
		"briefing": [
			"Kade has fallen back to the Iron Gate, the only pass through the Tarn hills. Two bases: a gatehouse that corks the gorge, and his main camp behind it.",
			"We finally have rocket artillery. Research it, bring it up and shell the gate from beyond its guns. Or find the goat track the shepherds swear goes round it.",
		],
		"objectives": ["Destroy the gatehouse headquarters", "Destroy the main camp headquarters"],
		"par": 1800, "map": "m6",
		"build": "all", "units": "all", "research": "all",
		"granted": ["vests", "medics", "drills", "engines", "plating", "marksman", "concrete", "grid"],
		"enemy_granted": ["vests", "engines", "plating", "concrete", "rangefinders"],
		"money": 2000, "player_life": "hq", "enemy_life": "hq", "ai": true, "ai_tempo_pct": 110,
	},
	{
		"id": "m7", "obj": "OBJ KEEP", "tutorial": false, "chapter": "Mission 7", "title": "Warden's Keep",
		"place": "Tarn heights", "when": "Day 14",
		"blurb": "The last fortress. Take the Keep on the Tarn heights and end it.",
		"briefing": [
			"This is what Kade has been building all along: a fortress on the Tarn heights, walls on walls, guns over every ramp, and a second base holding the river crossings below it.",
			"Take both headquarters and his brigade has nowhere left to run. Bring everything.",
		],
		"objectives": ["Destroy the river base headquarters", "Destroy the Keep"],
		"par": 2400, "map": "m7",
		"build": "all", "units": "all", "research": "all",
		"granted": ["vests", "medics", "drills", "ap", "optics", "engines", "plating", "workshops", "marksman", "artillery", "concrete", "walls", "grid", "contracts"],
		"enemy_granted": ["vests", "medics", "ap", "engines", "plating", "loaders", "concrete", "walls", "rangefinders", "belts"],
		"money": 2000, "player_life": "hq", "enemy_life": "hq", "ai": true, "ai_tempo_pct": 100,
	},
]


static func index_of(id: String) -> int:
	for i in LEVELS.size():
		if String(LEVELS[i]["id"]) == id:
			return i
	return -1


static func level(id: String) -> Dictionary:
	var i := index_of(id)
	return LEVELS[i] if i >= 0 else {}


## Index of the first level that is not training.
static func first_mission() -> int:
	for i in LEVELS.size():
		if not bool(LEVELS[i]["tutorial"]):
			return i
	return 0


## The level after this one, or -1 at the end of the campaign.
static func next_index(i: int) -> int:
	return i + 1 if i + 1 < LEVELS.size() else -1


static func speaker(key: String) -> Dictionary:
	return SPEAKERS.get(key, {"name": key.capitalize(), "role": "", "colour": "cccccc"})


static func speaker_colour(key: String) -> Color:
	return Color.html(String(speaker(key)["colour"]))


## Stars for a winning time: 3 at or under par, 2 within 1.5 x par, else 1.
static func stars(id: String, seconds: int) -> int:
	var par := int(level(id).get("par", 600))
	if seconds <= par:
		return 3
	if seconds * 2 <= par * 3:
		return 2
	return 1


## Score for a win. Time counts most: 10 points for every second under
## twice the par time. The fight adds a fifth of the value destroyed, less
## a tenth of the value lost. The opponent level scales the total.
static func score(id: String, seconds: int, kill_value: int, loss_value: int, difficulty: int) -> int:
	var par := int(level(id).get("par", 600))
	var time_part := maxi(0, 2 * par - seconds) * 10
	var fight_part := maxi(0, kill_value / 5 - loss_value / 10)
	return (time_part + fight_part) * DIFFICULTY_SCORE_PCT[clampi(difficulty, 0, 2)] / 100


## Seconds as m:ss (or h:mm:ss past an hour).
static func clock(seconds: int) -> String:
	if seconds >= 3600:
		return "%d:%02d:%02d" % [seconds / 3600, (seconds / 60) % 60, seconds % 60]
	return "%d:%02d" % [seconds / 60, seconds % 60]
