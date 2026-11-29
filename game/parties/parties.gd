class_name Parties
extends RefCounted
## Party packs. A party changes how things look and what they are called.
## It never changes the rules. Adding an entry here adds a party.

const NATO := 0
const RUSSIA := 1

## team: marking colour. paint: base paint the whole kit is tinted with.
## names: optional per-class display names, keyed by the class key.
const LIST: Array[Dictionary] = [
	{
		"key": "nato", "name": "NATO", "motto": "Many capitals, one line.",
		"team": Color(0.16, 0.45, 0.95), "paint": Color(0.47, 0.5, 0.36), "paint2": Color(0.62, 0.58, 0.44),
		"names": {"tank": "Battle Tank", "ifv": "Fighting Vehicle", "scout": "Scout Car"}
	},
	{
		"key": "russia", "name": "USSR", "motto": "Distance is a weapon.",
		"team": Color(0.92, 0.2, 0.16), "paint": Color(0.3, 0.38, 0.27), "paint2": Color(0.24, 0.29, 0.23),
		"names": {"tank": "Battle Tank", "ifv": "Fighting Vehicle", "scout": "Scout Car"}
	},
	{
		"key": "test", "name": "Third Party", "motto": "Proof that parties are data.",
		"team": Color(0.95, 0.75, 0.15), "paint": Color(0.55, 0.5, 0.4), "paint2": Color(0.45, 0.4, 0.32),
		"names": {}
	}
]


static func unit_name(party: int, cls: int) -> String:
	var u: Dictionary = Tables.UNITS[cls]
	var names: Dictionary = LIST[party]["names"]
	return names.get(u["key"], u["name"])
