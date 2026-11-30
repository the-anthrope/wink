class_name CampaignScripts
extends RefCounted
## What happens inside each campaign level: radio talk, objectives,
## training hints, waves and reinforcements. sim/mission.gd runs it.
##
## A level is a few tracks that run side by side; each track is a list of
## steps run in order. Steps:
##   {"say": speaker, "text": line}          radio line (speakers: Campaign.SPEAKERS)
##   {"objective": id, "text": t}            a new objective
##   {"done": id}                            objective achieved
##   {"done_if": cond, "objective": id}      achieved if the condition holds now
##   {"fail_if": cond, "objective": id}      failed if the condition holds now
##   {"teach": text, "to": target(s), ...}   a training instruction, held until it
##                                           is done (see "Training" below)
##   {"hint": text, "to": target(s)}         a standing hint, pointed but not held
##                                           ("" clears)
##   {"show": [ui keys]} / {"show": "all"}   bring in pieces of a lean level's interface
##   {"slow": percent}                       run the battle slower (100 is normal)
##   {"deselect": true}                      empty the player's selection
##   {"clear": [flags]}                      forget things the player did, so a step
##                                           can wait for them again
##   {"marker": point}                       a beacon on the ground ("" clears)
##   {"timer": seconds, "text": t}           a countdown shown on screen
##   {"wait": seconds}
##   {"until": cond}                         hold the track until it holds
##   {"spawn": "enemy"|"player", "at": point, "units": [[key, n]...], "tag": t,
##    "attack": point | "move": point, "hunt": bool}
##   {"reveal": point, "r": cells, "secs": s}  lift the fog there for a while
##   {"ping": point}                         flash it on the minimap
##   {"allow": {"build": [...], "units": [...]}}
##   {"money": n}  {"set": flag}  {"win": true}  {"lose": true}
## Conditions:
##   {"flag": f} {"selected": n} {"time": s} {"zone": z, "who": "player"|"enemy", "count": n}
##   {"zone_clear": z} {"built": key, "count": n} {"placed": key} {"trained": n}
##   {"kills": n} {"units": n} {"tag_dead": t} (every tagged building and unit gone)
##   {"hq_dead": t} (every tagged headquarters gone) {"tag_arrived": t, "point": p, "r": n}
##   {"enemy_left": n} {"any": [...]} {"all": [...]}
##   {"secs": s} (since this step began) {"tally": flag, "n": k} (a counted flag)
##   {"sees": point} (the player has eyes on it now)
## A step waiting on the world ("until", "teach") may give "timeout": s,
## after which it goes on anyway. A "teach" step waiting on the player gives
## "help": s instead: after that the coach points again (at "help_to", with
## "help_texts", when given) and offers a SKIP; it never goes on by itself.
## Points, zones and tags come from CampaignMaps.
##
## Training ("teach" steps, read by ui/coach.gd through the HUD):
##   "to": one target or a list; the first one that applies now is pointed at,
##     so ["place_ok", "build:power", "tab_build"] walks the player through
##     BUILD, then Power Plant, then BUILD HERE. Targets:
##       HUD keys: minimap sel_all need_sel (ALL, while nothing is selected)
##       sel_inf sel_veh group1 save1 (group I, once something is selected)
##       minimap_troops (the player's troops on the map) intel_close
##       box box_again (BOX, once an empty box has turned it off) intel pause
##       funds power units time
##       objectives card tab_build tab_inf tab_veh tab_res place_ok move
##       attack (not once armed) stop deselect
##       "build:<building>" its BUILD tile (not while placing one)
##       "train:<unit>" its training tile
##       "spot:<point>" a place on the ground (it gets a beacon)
##       "place:<point>" while placing a building: the place, then BUILD
##       HERE once the outline is on it
##       "area:<point>" a place to ATTACK: the ground the order clears
##       "unit:mine" one of the player's soldiers, "unit:<tag>" a tagged one
##       "foe:<tag>" a visible enemy of the tag
##       "own:<building>" the player's building of that type
##   "texts": one line per target, used instead of the main text.
##   "lock": dim the screen and let only the target be touched (pause stays).
##   "next": wait for a tap anywhere (for explaining a piece of the HUD).
##   "do" (or "dos", one per target): tap, hold, look, pinch, drag.
##   "title": the small heading. "mouse": the text to use with a mouse.
##   "frame": a target to bring into view when the step starts, unmarked.
##   "quiet": show nothing until help is due (an objective the player is
##   working on). "noskip": no SKIP (an objective's own step).
##   In texts, {tap}/{Tap} read tap or click, {order}/{Order} tap or
##   right-click (orders are a right-click with a mouse).
## Lean HUD keys for "show" (and Campaign "ui"): the targets above plus
## tab_* and "info" (the selection's details panel).

static var _cache: Dictionary = {}


static func tracks(id: String) -> Array:
	if not _cache.has(id):
		match id:
			"t1": _cache[id] = _t1()
			"t2": _cache[id] = _t2()
			"m1": _cache[id] = _m1()
			"m2": _cache[id] = _m2()
			"m3": _cache[id] = _m3()
			"m4": _cache[id] = _m4()
			"m5": _cache[id] = _m5()
			"m6": _cache[id] = _m6()
			"m7": _cache[id] = _m7()
			_: _cache[id] = []
	return _cache[id]


## The line shown on the victory screen: [speaker, text].
static func outro(id: String) -> Array:
	match id:
		"t1": return ["ortiz", "Post's down and the road is open. Good start, Commander."]
		"t2": return ["okafor", "Firebase Kilo is open for business."]
		"m1": return ["ortiz", "Camp's burning. Kade will feel that one."]
		"m2": return ["wren", "The mill's gone up. You can see the smoke from the line. So can he."]
		"m3": return ["ortiz", "Relay's off the air. Kade left in a staff car an hour before we got there."]
		"m4": return ["ortiz", "We found Battery Seven's crews in the quarry cellars. Alive. Every one of them."]
		"m5": return ["voss", "The pocket held. I'll put that in my report, Commander."]
		"m6": return ["ortiz", "The Iron Gate is open. Nothing between us and the Keep now."]
		"m7": return ["kade", "Commander. This is Kade. My people will lay down their arms. Look after them. The lights come back on across the Black Soil, one town at a time."]
	return ["ortiz", "Well done, Commander."]


## The line shown on the defeat screen.
static func defeat(id: String) -> Array:
	match id:
		"t1", "m4": return ["ortiz", "We've lost the group. Pull back, regroup, try another way in."]
		"m5": return ["ortiz", "The pocket's closed. Voss's column was too late."]
	return ["ortiz", "High Command is gone, Anvil. Fall back and try again."]


static func _wave(at: String, units: Array, tag: String = "") -> Dictionary:
	return {"spawn": "enemy", "at": at, "units": units, "attack": "hq", "hunt": true, "tag": tag}


# --- Training 1: one soldier, then the platoon, then a fight -------------------
# Fully guided at first: one thing on screen at a time, the rest of the
# screen held back until it is done. Each control appears as it is taught.
# The last objective is left to the player; help appears only if they stall.

static func _t1() -> Array:
	return [[
		{"say": "ortiz", "text": "Anvil, Ortiz. The Blackout took the satellites, so we do this the old way. I'll talk you through it."},
		{"wait": 2},
		# One soldier: pick him, send him.
		{"teach": "These are your troops. {Tap} one soldier to take command of him.", "to": "unit:mine", "lock": true,
			"until": {"selected": 1}, "help": 25, "title": "YOUR TROOPS"},
		{"clear": ["move_order"]},
		{"teach": "Got him. Now {order} the glowing spot to send him there.", "to": "spot:walk", "lock": true,
			"until": {"flag": "move_order"}, "help": 25, "title": "MOVE"},
		{"teach": "That's it: pick who, then pick where.", "until": {"secs": 3}, "title": "MOVE"},
		# Looking around.
		{"clear": ["camera_moved"]},
		{"teach": "Drag one finger across the screen to look around.", "do": "look", "title": "LOOK AROUND",
			"mouse": "Push the pointer against the edge of the screen to look around.",
			"until": {"flag": "camera_moved"}, "help": 25},
		{"clear": ["zoomed"]},
		{"teach": "Pinch with two fingers to zoom in and out.", "do": "pinch", "title": "ZOOM",
			"mouse": "Roll the mouse wheel to zoom in and out.", "until": {"flag": "zoomed"}, "help": 20},
		# The map.
		{"show": ["minimap"]},
		{"teach": "Your map. The white box is your view. The bright dots are your troops.",
			"to": "minimap", "next": true, "title": "NEW  ·  MAP"},
		{"clear": ["minimap"]},
		{"teach": "{Tap} your troops on the map to jump the view to them.", "to": "minimap_troops", "lock": true,
			"until": {"flag": "minimap"}, "help": 20, "title": "MAP"},
		# Everyone at once.
		{"show": ["units"]},
		{"teach": "Your troop count: how many you have, and the most you can field.", "to": "units", "next": true, "title": "NEW  ·  TROOPS"},
		{"show": ["sel_all"]},
		{"clear": ["picked_all"]},
		{"teach": "{Tap} ALL to select your whole platoon at once.", "to": "sel_all", "lock": true,
			"until": {"flag": "picked_all"}, "help": 25, "title": "NEW  ·  ALL"},
		{"show": ["objectives"]},
		{"objective": "move", "text": "Move your platoon up the road"},
		{"teach": "Your orders appear here. A tick means done.", "to": "objectives", "next": true, "title": "NEW  ·  ORDERS"},
		{"clear": ["move_order"]},
		{"teach": "{Order} the beacon up the road. Everyone goes.", "to": "spot:rally", "lock": true,
			"until": {"flag": "move_order"}, "help": 25, "title": "MOVE"},
		{"teach": "Moving up.", "until": {"zone": "rally_zone", "who": "player", "count": 5}, "timeout": 40},
		{"done": "move"},
		# Under attack: the action all but stops until the player has acted.
		{"spawn": "enemy", "at": "ambush", "units": [["rifles", 3]], "tag": "ambush", "attack": "rally"},
		{"reveal": "ambush", "r": 5, "secs": 20},
		{"slow": 12},
		{"deselect": true},
		{"say": "ortiz", "text": "Contact, north! They've seen you!"},
		{"clear": ["picked_all"]},
		{"teach": "You're under attack! {Tap} ALL to grab everyone.", "to": "sel_all", "lock": true,
			"until": {"flag": "picked_all"}, "help": 20, "title": "DEFEND"},
		{"clear": ["attack_order"]},
		{"teach": "Now {order} an enemy soldier. Everyone opens fire on him.", "to": "foe:ambush", "lock": true,
			"until": {"any": [{"flag": "attack_order"}, {"tag_dead": "ambush"}]}, "help": 20, "title": "DEFEND"},
		{"slow": 100},
		{"teach": "Your troops also shoot on their own at anything that comes close.", "to": "foe:ambush",
			"until": {"tag_dead": "ambush"}, "timeout": 40, "title": "DEFEND"},
		{"say": "ortiz", "text": "Good shooting. That was their advance party. The rest are in the village."},
		# Sending them in: the ATTACK order.
		{"show": ["card", "attack"]},
		{"objective": "scouts", "text": "Clear the enemy scouts from Kesra"},
		{"reveal": "village", "r": 5, "secs": 12},
		{"clear": ["attack_armed", "amove_order"]},
		{"teach": "ATTACK sends troops in to fight.", "to": ["attack", "sel_all"], "lock": true,
			"texts": ["ATTACK: your troops go there and fight every enemy on the way. {Tap} it.", "{Tap} ALL first."],
			"until": {"flag": "attack_armed"}, "help": 25, "title": "NEW  ·  ATTACK"},
		{"teach": "Now {tap} the village to attack it.", "to": "area:village", "lock": true,
			"until": {"flag": "amove_order"}, "help": 25, "title": "ATTACK"},
		{"teach": "Your platoon is clearing Kesra.", "to": "foe:scouts", "until": {"tag_dead": "scouts"}, "timeout": 150},
		{"done_if": {"tag_dead": "scouts"}, "objective": "scouts"},
		# Picking by kind, and the plain move.
		{"show": ["sel_inf", "sel_veh"]},
		{"teach": "INF selects only soldiers. VEH selects only vehicles.", "to": "sel_inf", "next": true, "title": "NEW  ·  INF  ·  VEH"},
		{"clear": ["kind"]},
		{"teach": "{Tap} VEH to pick out your fighting vehicle.", "to": "sel_veh", "lock": true,
			"until": {"flag": "kind"}, "help": 20, "title": "VEH"},
		{"clear": ["picked_all"]},
		{"teach": "{Tap} ALL to take back the whole platoon.", "to": "sel_all", "lock": true,
			"until": {"flag": "picked_all"}, "help": 20, "title": "ALL"},
		{"show": ["move"]},
		{"clear": ["move_pressed", "move_order"]},
		{"teach": "MOVE is the other order: straight there, no stopping to fight. Good for getting out of trouble. {Tap} it.",
			"to": "move", "lock": true, "until": {"flag": "move_pressed"}, "help": 20, "title": "NEW  ·  MOVE"},
		{"teach": "Now {order} the beacon to regroup on the road.", "to": "spot:regroup", "lock": true,
			"until": {"flag": "move_order"}, "help": 20, "title": "MOVE"},
		# On your own: the first try is the player's; help comes only if they stall.
		{"objective": "post", "text": "Destroy the forward post"},
		{"reveal": "post", "r": 6, "secs": 10},
		{"say": "ortiz", "text": "Their forward post is north, past the stream: a watchtower, a generator and a handful of riflemen. Knock it flat."},
		{"clear": ["attack_armed", "amove_order", "attack_order"]},
		{"teach": "Your turn. Take the forward post.", "title": "ON YOUR OWN",
			"until": {"any": [{"flag": "amove_order"}, {"flag": "attack_order"}, {"zone_clear": "post_zone"}]},
			"help": 15, "help_to": ["attack", "need_sel", "area:post"],
			"help_texts": ["{Tap} ATTACK.", "{Tap} ALL first.", "Now {tap} the post."]},
		{"teach": "Clear the forward post.", "title": "ON YOUR OWN", "quiet": true, "noskip": true,
			"until": {"zone_clear": "post_zone"}, "help": 45, "help_to": ["attack", "need_sel", "area:post"],
			"help_texts": ["Still at it? {Tap} ATTACK.", "{Tap} ALL first.", "Now {tap} the post."]},
		{"done": "post"},
		{"win": true},
	]]


# --- Training 2: build, train, defend --------------------------------------------
# The first building is walked through tap by tap, placement included; the
# second only pointed at; the third placed by the player at a beacon. Then
# squads, the box and intel are each done once, not just read about, and
# the patrol is met with one guided order before a second comes in that is
# left to the player.

static func _t2() -> Array:
	var story := [
		{"say": "okafor", "text": "Okafor here, Commander. This meadow becomes Firebase Kilo. Everything we build costs money and runs on power."},
		{"wait": 2},
		{"teach": "This is your High Command. You can only build near it, and if it falls, you lose.", "to": "own:hq",
			"next": true, "title": "HIGH COMMAND"},
		{"show": ["funds"]},
		{"teach": "Your money. A supply run pays in every few seconds: the thin bar under it fills up to the next one.",
			"to": "funds", "next": true, "title": "NEW  ·  FUNDS"},
		# A power plant, one tap at a time, putting it where it goes.
		{"show": ["tab_build"]},
		{"objective": "power", "text": "Build a Power Plant"},
		{"teach": "Buildings come from the BUILD menu.", "to": ["place:power_spot", "build:power", "tab_build"], "lock": true,
			"texts": ["The outline is your new building. {Tap} the glowing spot to put it there.", "{Tap} Power Plant.", "{Tap} BUILD."],
			"until": {"placed": "power"}, "help": 30, "title": "NEW  ·  BUILD"},
		{"teach": "Going up. It builds itself.", "until": {"built": "power"}, "timeout": 40},
		{"done": "power"},
		{"show": ["power"]},
		{"teach": "Power. Left: what your buildings use. Right: what you make. Keep the right number bigger or buildings switch off.",
			"to": "power", "next": true, "title": "NEW  ·  POWER"},
		# A barracks: pointed at, nothing held back, placed where the player likes.
		{"objective": "barracks", "text": "Build a Barracks"},
		{"teach": "Now a Barracks, the same way.", "to": ["place_ok", "build:barracks", "tab_build"],
			"texts": ["Drag or tap it anywhere inside the white circle, then {tap} BUILD HERE.", "{Tap} Barracks.", "Now a Barracks, the same way. {Tap} BUILD."],
			"until": {"placed": "barracks"}, "help": 30, "title": "BUILD"},
		{"teach": "Going up.", "until": {"built": "barracks"}, "timeout": 40},
		{"done": "barracks"},
		# Training soldiers.
		{"show": ["tab_inf"]},
		{"objective": "train", "text": "Train five soldiers"},
		{"clear": ["train_taps"]},
		{"teach": "Soldiers come from the Barracks.", "to": ["train:rifles", "own:barracks"], "lock": true,
			"texts": ["{Tap} Rifleman five times. Each tap orders one soldier.", "{Tap} your Barracks."],
			"until": {"tally": "train_taps", "n": 5}, "help": 40, "title": "TRAIN"},
		{"teach": "Each one walks out when ready. The bar on the button shows the next one coming.", "to": "train:rifles",
			"until": {"trained": 2}, "timeout": 30, "title": "TRAIN"},
		# A bunker: placed by the player, at a beacon.
		{"objective": "bunker", "text": "Build a Gun Bunker by the bridge"},
		{"say": "okafor", "text": "Kade's patrols come down that road. A bunker by the bridge gives them something to think about."},
		# You can only build where you can see: eyes up the road first.
		{"clear": ["picked_all", "move_order"]},
		{"teach": "You can only build where you can see. {Tap} ALL.", "to": "sel_all", "lock": true,
			"until": {"flag": "picked_all"}, "help": 20, "title": "NEW  ·  SIGHT"},
		{"teach": "{Order} the road so they can see it.", "to": "spot:bunker_watch", "lock": true,
			"until": {"flag": "move_order"}, "help": 20, "title": "SIGHT"},
		{"teach": "Moving up.", "until": {"sees": "bunker_spot"}, "timeout": 40},
		{"teach": "Guard the road with a Gun Bunker.", "to": ["build:bunker", "tab_build", "place:bunker_spot"],
			"texts": ["{Tap} Bunker.", "Guard the road with a Gun Bunker. {Tap} BUILD.", "{Tap} the glowing spot to put the bunker there."],
			"until": {"placed": "bunker"}, "help": 40, "title": "DEFENCES"},
		{"teach": "Going up.", "until": {"built": "bunker"}, "timeout": 30},
		{"done": "bunker"},
		# Moving and selling.
		{"teach": "Hold a finger on any of your buildings to move it or sell it. Walls too.", "to": "own:barracks", "do": "hold",
			"mouse": "Hold the left button on any of your buildings, or right-click it, to move it or sell it. Walls too.",
			"until": {"flag": "hold_menu"}, "help": 15, "title": "MOVE OR SELL"},
		# Squads: save one, let go, call it back.
		{"show": ["groups"]},
		{"teach": "Squads: save a group once, call it back with one tap.", "to": "group1", "next": true, "title": "NEW  ·  SQUADS"},
		{"clear": ["group_saved"]},
		{"teach": "Save your soldiers as squad I.", "to": ["save1", "sel_all"], "lock": true, "dos": ["hold", "tap"],
			"texts": ["Hold I until it saves them.", "{Tap} ALL to select your soldiers."],
			"until": {"flag": "group_saved"}, "help": 30, "title": "SQUADS"},
		{"show": ["deselect"]},
		{"clear": ["deselected"]},
		{"teach": "Now let go of them: {tap} DESELECT.", "to": "deselect", "lock": true,
			"until": {"flag": "deselected"}, "help": 20, "title": "NEW  ·  DESELECT"},
		{"clear": ["group_recall"]},
		{"teach": "{Tap} I to call squad I back.", "to": "group1", "lock": true,
			"until": {"flag": "group_recall"}, "help": 20, "title": "SQUADS"},
		# Picking with a box.
		{"show": ["box"]},
		{"clear": ["box_on", "box"]},
		{"teach": "BOX picks just the troops you want. {Tap} it.", "to": "box", "lock": true,
			"until": {"flag": "box_on"}, "help": 20, "title": "NEW  ·  BOX"},
		{"teach": "Now drag across a few of your soldiers.", "do": "drag", "frame": "unit:mine", "to": "box_again", "dos": ["tap"],
			"texts": ["That box missed. {Tap} BOX again, then drag across your soldiers."], "until": {"flag": "box"}, "help": 20, "title": "BOX"},
		# What the troops have seen.
		{"show": ["intel"]},
		{"clear": ["intel_open", "intel_closed"]},
		{"teach": "INTEL shows what your troops have seen of the enemy. {Tap} it.", "to": "intel", "lock": true,
			"until": {"flag": "intel_open"}, "help": 20, "title": "NEW  ·  INTEL"},
		{"teach": "Close INTEL to get back to the battle.", "until": {"flag": "intel_closed"}, "help": 15,
			"help_to": "intel_close", "title": "INTEL"},
		{"show": ["time"]},
		{"teach": "The clock. Win faster for more stars.", "to": "time", "next": true, "title": "NEW  ·  TIME"},
		# Under attack: one guided order.
		{"wait": 2},
		{"say": "ortiz", "text": "Anvil, a patrol is coming down from the north. Six, maybe eight."},
		{"objective": "patrol", "text": "Beat off the patrols"},
		_wave("patrol_spawn", [["rifles", 5], ["rockets", 1]], "patrol"),
		{"ping": "patrol_spawn"},
		{"slow": 12},
		{"deselect": true},
		{"clear": ["picked_all"]},
		{"teach": "Under attack! {Tap} ALL to grab your soldiers.", "to": "sel_all", "lock": true,
			"until": {"flag": "picked_all"}, "help": 20, "title": "DEFEND"},
		{"clear": ["attack_armed", "amove_order"]},
		{"teach": "Send them to meet the patrol.", "to": ["attack", "area:bridge"], "lock": true,
			"texts": ["{Tap} ATTACK.", "{Tap} the bridge. Your soldiers and the bunker hold it together."],
			"until": {"flag": "amove_order"}, "help": 20, "title": "DEFEND"},
		{"slow": 100},
		{"show": "all"},
		{"teach": "Beat off the patrol.", "title": "DEFEND", "quiet": true, "noskip": true,
			"until": {"tag_dead": "patrol"}, "help": 45, "help_to": ["attack", "need_sel", "area:bridge"],
			"help_texts": ["Still at it? {Tap} ATTACK.", "{Tap} ALL first.", "Now {tap} the bridge."]},
		# Then on your own: reinforce, and meet the second patrol.
		{"say": "ortiz", "text": "Patrol's down. There'll be more."},
		{"teach": "Reinforce: train two more soldiers, your way.", "title": "ON YOUR OWN",
			"until": {"trained": 2}, "help": 25, "help_to": ["train:rifles", "own:barracks"],
			"help_texts": ["{Tap} Rifleman.", "{Tap} your Barracks."]},
		{"say": "ortiz", "text": "Second patrol on the road, Anvil. They're all yours."},
		_wave("patrol_spawn", [["rifles", 5], ["rockets", 1]], "patrol2"),
		{"ping": "patrol_spawn"},
		{"clear": ["attack_armed", "amove_order", "attack_order"]},
		{"teach": "Another patrol. Deal with it your way.", "title": "ON YOUR OWN",
			"until": {"any": [{"flag": "amove_order"}, {"flag": "attack_order"}, {"tag_dead": "patrol2"}]},
			"help": 20, "help_to": ["attack", "need_sel", "area:bridge"],
			"help_texts": ["{Tap} ATTACK.", "{Tap} ALL first.", "Now {tap} the bridge."]},
		{"teach": "Beat off the second patrol.", "title": "ON YOUR OWN", "quiet": true, "noskip": true,
			"until": {"tag_dead": "patrol2"}, "help": 45, "help_to": ["attack", "need_sel", "area:bridge"],
			"help_texts": ["Still at it? {Tap} ATTACK.", "{Tap} ALL first.", "Now {tap} the bridge."]},
		{"done": "patrol"},
		{"win": true},
	]
	# The training objective is met whenever the fifth soldier is out.
	var trained := [
		{"until": {"units": 5}},
		{"done": "train"},
	]
	return [story, trained]


# --- Mission 1: hold till dawn, then burn the camp -----------------------------

static func _m1() -> Array:
	var story := [
		{"say": "ortiz", "text": "They're through the line in strength, Anvil. Three columns, all heading for this road."},
		{"say": "voss", "text": "Commander, Voss. The army is mobilising. Hold that firebase until dawn. That's all I need from you."},
		{"objective": "hold", "text": "Hold the firebase until dawn"},
		{"timer": 360, "text": "Dawn in"},
		{"until": {"time": 360}},
		{"done": "hold"},
		{"say": "ortiz", "text": "First light. The columns are falling back to lick their wounds."},
		# Wren brings a real relief column (owner, 2026-11-30): the first armour
		# the player commands, enough to make the siege of the camp quick.
		# 8 vehicles, 15 heavy gunners (rocket soldiers), 5 assault troops (riflemen).
		{"spawn": "player", "at": "wren", "units": [["tank", 3], ["ifv", 3], ["scout", 2], ["rockets", 15], ["rifles", 5]],
			"tag": "wren", "move": "wren_goal"},
		{"ping": "wren"},
		{"objective": "wren", "text": "Bring Wren's team in"},
		{"say": "wren", "text": "Anvil, Wren. Relief column from the east: eight vehicles, two platoons, and pictures. Keep the doorstep clear."},
		{"until": {"any": [{"tag_arrived": "wren", "point": "wren_goal", "r": 7}, {"tag_dead": "wren"}, {"time": 600}]}},
		{"done_if": {"tag_arrived": "wren", "point": "wren_goal", "r": 7}, "objective": "wren"},
		{"fail_if": {"tag_dead": "wren"}, "objective": "wren"},
		{"say": "wren", "text": "Their staging camp is north-east, behind the stream. Fuel, a barracks, three bunkers. Sending you the picture."},
		{"reveal": "camp", "r": 8, "secs": 12},
		{"objective": "camp", "text": "Destroy the staging camp"},
		{"until": {"hq_dead": "camp"}},
		{"done": "camp"},
		{"win": true},
	]
	var waves := [
		{"wait": 45},
		{"say": "ortiz", "text": "First column on the north road. Infantry."},
		_wave("spawn_n", [["rifles", 6]]),
		{"wait": 70},
		{"say": "ortiz", "text": "West gap. They're probing the woods."},
		_wave("spawn_w", [["rifles", 5], ["rockets", 2]]),
		{"wait": 70},
		{"say": "ortiz", "text": "East side, through the marsh. Watch the ford."},
		_wave("spawn_e", [["rifles", 6], ["rockets", 2]]),
		{"wait": 60},
		_wave("spawn_n", [["rifles", 5], ["rockets", 2]]),
		_wave("spawn_w", [["rifles", 4]]),
		{"wait": 70},
		{"say": "ortiz", "text": "Here comes the big one. All three gaps at once."},
		_wave("spawn_n", [["rifles", 6], ["rockets", 2]]),
		_wave("spawn_w", [["rifles", 5], ["rockets", 1]]),
		_wave("spawn_e", [["rifles", 5], ["rockets", 1]]),
	]
	return [story, waves]


# --- Mission 2: the mill ---------------------------------------------------------

static func _m2() -> Array:
	return [[
		{"say": "ortiz", "text": "Velno mill, far bank of the Askel. Kade's had a day with shovels."},
		{"say": "okafor", "text": "Armour Factory and Research Lab are cleared for you, Commander. Tanks won't cross that river by wishing."},
		{"objective": "base", "text": "Build an Armour Factory"},
		{"objective": "mill", "text": "Destroy the Velno headquarters"},
		{"until": {"any": [{"built": "works"}, {"time": 300}]}},
		{"done": "base"},
		{"wait": 60},
		{"say": "wren", "text": "Drone pass over the mill. The road bridge is a kill zone. There's a ford upstream to the west, and a footbridge out east. Both longer."},
		{"reveal": "enemy_hq", "r": 7, "secs": 10},
		{"wait": 200},
		{"say": "kade", "text": "Commander. I've read about you. Careful. Rivers are cold this time of year."},
		{"until": {"hq_dead": "mill"}},
		{"done": "mill"},
		{"win": true},
	]]


# --- Mission 3: infantry up the valley ------------------------------------------

static func _m3() -> Array:
	return [[
		{"say": "ortiz", "text": "Bridges are gone, Anvil. It's boots only up the Marek valley."},
		{"say": "kade", "text": "Commander. You walk up my valley without your tanks. Brave."},
		{"say": "ortiz", "text": "Hill 412 is at the top. His relay station's on it. Mind the towers: they see over the trees."},
		{"objective": "relay", "text": "Destroy the relay station on Hill 412"},
		{"wait": 60},
		{"say": "okafor", "text": "Marksman School is on the research list once you have a Lab. Long rifles would earn their keep in a valley like this."},
		{"wait": 240},
		{"say": "wren", "text": "Drone's up for thirty seconds. The valley splits ahead: a path under the west cliff, and the east one under a tower."},
		{"reveal": "enemy_hq", "r": 8, "secs": 10},
		{"until": {"hq_dead": "relay"}},
		{"done": "relay"},
		{"win": true},
	]]


# --- Mission 4: the quarry, no base ---------------------------------------------

static func _m4() -> Array:
	return [[
		{"say": "ortiz", "text": "Battery Seven's last position is south-east of the quarry. Nobody's answering."},
		{"say": "voss", "text": "Commander, that quarry sits on the whole road net. I want it today."},
		{"objective": "outpost", "text": "Destroy the quarry command post"},
		{"reveal": "enemy_hq", "r": 6, "secs": 10},
		{"wait": 25},
		{"say": "wren", "text": "Three ways in: the south cutting, a west cutting through the woods, and the haul road round the lake to the north-east. South is the short one. It's also the one with all the guns."},
		{"wait": 120},
		{"say": "kade", "text": "You can't build out here, Commander. Every soldier you lose is one you don't get back."},
		{"until": {"hq_dead": "outpost"}},
		{"done": "outpost"},
		{"win": true},
	]]


# --- Mission 5: the cauldron ------------------------------------------------------

static func _m5() -> Array:
	var story := [
		{"say": "ortiz", "text": "Columns north, west and east. They mean to close the pocket."},
		{"say": "voss", "text": "Relief column is on its way, Commander. Within the hour."},
		{"say": "ortiz", "text": "He said that yesterday."},
		{"objective": "hold", "text": "Hold the quarry until the relief column arrives"},
		{"timer": 780, "text": "Relief column in"},
		{"until": {"time": 780}},
		{"done": "hold"},
		{"spawn": "player", "at": "relief", "units": [["tank", 4], ["ifv", 3], ["rifles", 8]], "tag": "relief", "move": "hq"},
		{"ping": "relief"},
		{"say": "voss", "text": "Relief column at the south road. Told you, Commander."},
		{"objective": "clear", "text": "Destroy the last attackers"},
		{"until": {"enemy_left": 0}},
		{"done": "clear"},
		{"win": true},
	]
	var waves := [
		{"wait": 40},
		_wave("spawn_n", [["rifles", 6], ["rockets", 2]]),
		{"wait": 60},
		_wave("spawn_w", [["rifles", 6], ["scout", 1]]),
		{"wait": 60},
		_wave("spawn_e", [["rifles", 6], ["rockets", 2], ["ifv", 1]]),
		{"wait": 70},
		_wave("spawn_nw", [["rifles", 5], ["rockets", 2]]),
		_wave("spawn_ne", [["rifles", 5], ["rockets", 2]]),
		{"wait": 70},
		{"say": "kade", "text": "Your general is late again, Commander. I'd stop waiting for him."},
		_wave("spawn_n", [["ifv", 2], ["tank", 1], ["rifles", 6]]),
		{"wait": 80},
		_wave("spawn_w", [["rifles", 6], ["rockets", 3], ["ifv", 1]]),
		_wave("spawn_e", [["rifles", 6], ["rockets", 3], ["ifv", 1]]),
		{"wait": 80},
		_wave("spawn_n", [["tank", 2], ["ifv", 2], ["rifles", 8]]),
		{"wait": 80},
		_wave("spawn_nw", [["rifles", 8], ["rockets", 4]]),
		_wave("spawn_ne", [["ifv", 2], ["scout", 2]]),
		{"wait": 80},
		{"say": "ortiz", "text": "Everything he has left is coming at once."},
		_wave("spawn_n", [["tank", 2], ["ifv", 2]]),
		_wave("spawn_w", [["rifles", 8], ["rockets", 3]]),
		_wave("spawn_e", [["rifles", 8], ["rockets", 3]]),
		{"wait": 80},
		_wave("spawn_n", [["tank", 3], ["ifv", 2], ["rifles", 8], ["rockets", 4]]),
	]
	return [story, waves]


# --- Mission 6: the Iron Gate -------------------------------------------------------

static func _m6() -> Array:
	var story := [
		{"say": "ortiz", "text": "The Iron Gate. The gatehouse corks the gorge; his main camp sits behind it."},
		{"say": "okafor", "text": "Rocket Artillery is on the research list. Deploy it out of the bunkers' reach and let it work."},
		{"objective": "gate", "text": "Destroy the gatehouse headquarters"},
		{"objective": "main", "text": "Destroy the main camp headquarters"},
		{"wait": 60},
		{"say": "wren", "text": "The shepherds were right: there's a goat track up the east side. Narrow, slow, and one tower watching it."},
		{"reveal": "track_start", "r": 4, "secs": 8},
		{"ping": "track_end"},
		{"wait": 140},
		{"say": "kade", "text": "Everyone finds my gate, Commander. Nobody gets through it."},
	]
	var gate := [
		{"until": {"hq_dead": "gate"}},
		{"done": "gate"},
		{"say": "ortiz", "text": "Gatehouse is down! The gorge is open."},
	]
	var main := [
		{"until": {"hq_dead": "main"}},
		{"done": "main"},
	]
	return [story, gate, main]


# --- Mission 7: the Keep --------------------------------------------------------------

static func _m7() -> Array:
	var story := [
		{"say": "voss", "text": "Commander, this is it. Take the Keep and the province is ours again."},
		{"say": "ortiz", "text": "River base on the west bank guards the fords. The Keep is up on the heights. Two ramps, double walls."},
		{"say": "wren", "text": "His power plants on the Keep's east side are out in the open. Cut them and half his guns go dark."},
		{"objective": "river", "text": "Destroy the river base headquarters"},
		{"objective": "keep", "text": "Destroy the Keep"},
		{"wait": 120},
		{"say": "kade", "text": "You've come a long way, Anvil. This is as far as it goes."},
	]
	var river := [
		{"until": {"hq_dead": "river"}},
		{"done": "river"},
		{"say": "ortiz", "text": "River base is gone. The fords are ours."},
	]
	var keep := [
		{"until": {"hq_dead": "keep"}},
		{"done": "keep"},
	]
	return [story, river, keep]
