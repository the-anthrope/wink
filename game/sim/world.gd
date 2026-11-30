class_name World
extends RefCounted
## The whole battle as flat integer arrays, advanced by step() ten times a
## second. No nodes, no drawing, no floats. The same orders always give the
## same battle. The view reads these arrays and the event list; the player
## and the opponents change the world only through issue().

const MAX_UNITS := 320
const MAX_BLDS := 600  ## Every wall section counts. Power ordering allows up to 1000.
const MAX_PROJ := 256
const BLD_REF := 100000
const PATHS_PER_TICK := 4
const FIELD_GROUP := 3      ## A group this big moves on a shared flow field.
const MARCH_SLACK := 3      ## Cells beyond a close-standing clump's own room that still count as part of it.
const MARCH_LINK := 1       ## Units in the same or touching cells belong to one clump: a gap between them breaks it.
const MARCH_WAIT := 8       ## Ticks at most a body waits for its members to finish the step they are on.
const MARCH_RINGS := 14     ## How far from the goal a second body may be set down.
const SETTLE_TRIES := 4     ## Times a unit kept off its place looks for the nearest free one, for one order.
const PRESS_CELLS := 2      ## Cells at most a fighting unit steps up to let the rear in, for one target.
const PRESS_HEALTH_PCT := 60  ## Only a unit in better health than this steps up.
const PRESS_TICKS := 6      ## How long a call to step up stands.
const FIELD_BUDGET := 1400  ## Cells of flow field worked out per tick.
const FIELD_MAX := 20
const FIELD_INF := 1 << 28

# Unit orders.
const O_IDLE := 0
const O_MOVE := 1
const O_AMOVE := 2
const O_ATTACK := 3

# Player and opponent orders, as logged.
const OR_MOVE := 0
const OR_ATTACK := 1
const OR_STOP := 2
const OR_BUILD := 3
const OR_TRAIN := 4
const OR_RESEARCH := 5
const OR_CANCEL := 6
const OR_SELL := 7
const OR_RALLY := 8
const OR_WALL := 9      ## A whole wall line: [_, side, x0, y0, x1, y1]
const OR_RELOCATE := 10 ## Move a building: [_, side, bld, x, y]
const OR_RESTORE := 11  ## Rebuild a ruin: [_, side, ruin id]

# Events for the view. Each is an array starting with one of these.
const EV_FIRE := 0        ## [_, shooter_ref, weapon, sx, sy, tx, ty, ticks]
const EV_IMPACT := 1      ## [_, weapon, x, y]
const EV_UNIT_DIED := 2   ## [_, unit, cls, side, x, y, weapon]
const EV_BLD_DIED := 3    ## [_, bld, type, side, x, y, quietly (sold, moved, built over)]
const EV_BUILT := 4       ## [_, bld, type, side]
const EV_UNIT_READY := 5  ## [_, unit, cls, side, bld]
const EV_PAYOUT := 6      ## [_, side, amount]
const EV_ALERT := 7       ## [_, side, x, y]
const EV_RESEARCHED := 8  ## [_, side, research]
const EV_POWER := 9       ## [_, bld, powered]
const EV_OVER := 10       ## [_, winning_team]
const EV_PLACED := 11     ## [_, bld, type, side]
const EV_BOUNTY := 12     ## [_, side, amount, x, y]
const EV_HIT := 13        ## [_, target_ref, weapon, attacker side, damage done]
const EV_INTEL := 14      ## [_, team, enemy_side, research]
const EV_SHOUT := 15      ## [_, side, kind (0 fall back, 1 last stand), unit, unit, unit]: a few of a group call out an order.

const LIFE_HQ := 0
const LIFE_ANY := 1
const LIFE_SCRIPT := 2

const VIS_EXPLORED := 1
const VIS_NOW := 2
## No building within this many cells of an enemy unit the builder can see
## (owner, 2026-11-30: "one is not allowed to build in fog of war, or an aoe
## with enemy presence"); a site already going up pauses while one is.
const BUILD_CLEAR := 6
const VIS_CLOSE := 4

var map: MapData
var w: int
var h: int
var tick: int = 0
var n_sides: int = 0
var winner_team: int = -1
var events: Array = []
var orders_log: Array = []
var record_orders: bool = false
var ais: Array = []
var mission: Mission = null     ## The campaign level's script, if this is a campaign battle.

# Grids.
var terrain: PackedByteArray
var height: PackedByteArray
var cost_inf: PackedInt32Array
var cost_veh: PackedInt32Array
var occ_unit: PackedInt32Array  ## The vehicle in each cell: id + 1, or 0. A vehicle holds the whole cell.
## Foot soldiers pack closer: up to INF_SLOTS share a cell, each in its own
## place (a 2 x 2 block), never with a vehicle.
const INF_SLOTS := 4
const SLOT_X: Array[int] = [-1, 1, -1, 1]
const SLOT_Y: Array[int] = [-1, -1, 1, 1]
var inf_at: PackedInt32Array    ## Per cell, INF_SLOTS places: soldier id + 1, or 0.
var inf_n: PackedByteArray      ## Soldiers in each cell.
var occ_bld: PackedInt32Array
## What is left of destroyed buildings, which their side may rebuild for
## less: {id, side, type, x, y, until}. Walls and towers leave none.
var ruins: Array[Dictionary] = []
var _ruin_seq: int = 0
var wrecks: Array[Vector2i] = []  ## Cells blocked to vehicles by a wreck: (cell, tick it clears).
var vis: Array[PackedByteArray] = []
var _vision_ready := false   ## Sight has been worked out at least once (a fresh world has none yet).
var intel: Array[Intel] = []   ## What each team knows about its enemies.
var los_low: PackedByteArray   ## Cost to look through each cell from low ground.
var los_high: PackedByteArray  ## The same from high ground.
var _los_none: PackedByteArray  ## All clear, for towers.
## The same two per team, with the walls of every other team added: you see
## through your own walls and not through anyone else's.
var _los_low_t: Array[PackedByteArray] = []
var _los_high_t: Array[PackedByteArray] = []
var _wall_sig: int = -1
var _wall_cells: Dictionary = {}  ## cell -> team, of every finished wall

# Sides.
var s_team: PackedInt32Array
var s_party: PackedInt32Array
var s_money: PackedInt32Array
var s_supply: PackedInt32Array
var s_used: PackedInt32Array
var s_short: PackedByteArray     ## 1 while a side asks for more energy than it makes: its building sites wait.
var s_alive: PackedByteArray
var s_units: PackedInt32Array
var s_income_pct: PackedInt32Array
var s_dmg_pct: PackedInt32Array
var s_prod_pct: PackedInt32Array   ## How fast its barracks and factories turn out units, in percent (opponent level).
var s_alert_tick: PackedInt32Array
var s_built: PackedInt32Array
var s_lost: PackedInt32Array
var s_kills: PackedInt32Array
var s_earned: PackedInt32Array
var s_last_pay: PackedInt32Array
var s_mods: Array[PackedInt32Array] = []
var s_research: Array[PackedByteArray] = []
## What each side may use in this battle (a campaign level hides the rest):
## one byte per building type, unit class and research item, 1 = allowed.
var s_allow_bld: Array[PackedByteArray] = []
var s_allow_unit: Array[PackedByteArray] = []
var s_allow_res: Array[PackedByteArray] = []
## How a side is beaten: LIFE_HQ when its last headquarters falls,
## LIFE_ANY when it has no unit and no building but walls left, LIFE_SCRIPT
## never by these rules (the mission script decides).
var s_life: PackedInt32Array
var s_kill_value: PackedInt32Array  ## Price of everything it has destroyed.
var s_lost_value: PackedInt32Array  ## Price of everything it has lost in battle.
var reveals: Array = []            ## Fog lifted by the mission: [team, x, y, radius, until tick].
var n_teams: int = 0

# Units.
var u_top: int = 0
var u_hp: PackedInt32Array
var u_gen: PackedInt32Array
var u_side: PackedInt32Array
var u_cls: PackedInt32Array
var u_x: PackedInt32Array
var u_y: PackedInt32Array
var u_px: PackedInt32Array
var u_py: PackedInt32Array
var u_move_t: PackedInt32Array
var u_move_total: PackedInt32Array
var u_dir: PackedInt32Array
var u_prem: PackedInt32Array  ## Tenths of a tick carried from one step to the next.
var u_march: PackedInt32Array ## The march it is on (a number it shares with its mates), or 0. See _march_plan.
var u_slow: PackedInt32Array  ## Tenths of a tick added to its every step on a march: all keep the slowest one's pace.
var u_press: PackedInt32Array ## Until this tick a friend held up behind it is calling it to step up (see _press_forward).
var u_crept: PackedByteArray  ## Cells it has stepped up for its present target.
var u_settle: PackedByteArray ## Times it has looked for another place on this order (see _resettle).
var u_slot: PackedByteArray   ## A soldier's place in its cell (see SLOT_X, SLOT_Y).
var u_pslot: PackedByteArray  ## Its place before its last step, for drawing the walk.
var u_order: PackedInt32Array
var u_dx: PackedInt32Array
var u_dy: PackedInt32Array
var u_gx: PackedInt32Array
var u_gy: PackedInt32Array
var u_hx: PackedInt32Array
var u_hy: PackedInt32Array
var u_target: PackedInt32Array
var u_tgen: PackedInt32Array
var u_cool: PackedInt32Array
var u_burst: PackedInt32Array
var u_wait: PackedInt32Array
var u_stuck: PackedInt32Array
var u_need: PackedByteArray
var u_avoid: PackedByteArray
var u_chase: PackedInt32Array
var u_aim_x: PackedInt32Array
var u_aim_y: PackedInt32Array
var u_pi: PackedInt32Array
var u_dep: PackedInt32Array
var u_field: PackedInt32Array   ## Flow field the unit is following, -1 none.
var u_ofield: PackedInt32Array  ## The field of its standing order, to go back to after a fight.
var u_path: Array[PackedInt32Array] = []
var u_script: PackedByteArray   ## 1: a mission-scripted unit, which no opponent AI takes over.
var u_retry: PackedByteArray    ## Times in a row its way ran out short of its goal with no progress.
var u_best: PackedInt32Array    ## The closest it has come to its goal on this order (cells).
var u_retry_at: PackedInt32Array  ## It looks for a way again no sooner than this tick.
var u_reach: PackedByteArray    ## Its goal, ignoring other units: 0 not yet checked, 1 reachable, 2 not.
var u_cbest: PackedInt32Array   ## Closest it has come to the target it is chasing.
var u_cfail: PackedByteArray    ## Chase legs in a row that brought it no closer.
var u_noacq: PackedInt32Array   ## It takes no new target before this tick (after letting one go).
var u_slack: PackedByteArray    ## How near its goal counts as there (wider when a group converges on one spot).
var u_ax: PackedInt32Array      ## The zone of an area assault: centre...
var u_ay: PackedInt32Array
var u_ar: PackedByteArray       ## ...and radius in cells; 0 when the unit has no zone.
var _area_cache: Dictionary = {}  ## This tick: zone key -> enemies known inside it.
var _area_load: Dictionary = {}   ## This tick: target -> how many units are shooting at it.
var _area_tick: int = -1
var u_ignore: PackedInt32Array      ## A target this unit has given up on for now (-1: none)...
var u_ignore_until: PackedInt32Array  ## ...until this tick.
var u_still: PackedInt32Array       ## Ticks it has had a target without moving or firing.

# Buildings.
var b_top: int = 0
var b_hp: PackedInt32Array
var b_gen: PackedInt32Array
var b_side: PackedInt32Array
var b_type: PackedInt32Array
var b_x: PackedInt32Array
var b_y: PackedInt32Array
var b_prog: PackedInt32Array
var b_done: PackedByteArray
var b_powered: PackedByteArray
var b_seq: PackedInt32Array
var b_cool: PackedInt32Array
var b_target: PackedInt32Array
var b_tgen: PackedInt32Array
var b_work: PackedInt32Array
var b_paid: PackedByteArray
var b_paid_amt: PackedInt32Array   ## What was paid for the item under way, refunded exactly on a cancel.
var b_rx: PackedInt32Array
var b_ry: PackedInt32Array
var b_aim_x: PackedInt32Array
var b_aim_y: PackedInt32Array
var b_queue: Array[PackedInt32Array] = []

# Projectiles.
var p_t: PackedInt32Array
var p_w: PackedInt32Array
var p_side: PackedInt32Array
var p_tx: PackedInt32Array
var p_ty: PackedInt32Array
var p_ref: PackedInt32Array
var p_gen: PackedInt32Array
var p_src: PackedInt32Array
var p_bonus: PackedInt32Array

# Table columns, copied once for speed.
var uc_kind: PackedInt32Array
var uc_cost: PackedInt32Array
var uc_time: PackedInt32Array
var uc_hp: PackedInt32Array
var uc_arm: PackedInt32Array
var uc_period: PackedInt32Array
var uc_sight: PackedInt32Array
var uc_weapon: PackedInt32Array
var uc_at: PackedInt32Array
var uc_needs: PackedInt32Array
var uc_deploy: PackedInt32Array
var uc_crush: PackedByteArray
var bc_cost: PackedInt32Array
var bc_time: PackedInt32Array
var bc_hp: PackedInt32Array
var bc_size: PackedInt32Array
var bc_energy: PackedInt32Array
var bc_sight: PackedInt32Array
var bc_weapon: PackedInt32Array
var bc_needs: PackedInt32Array
var wp_soft: PackedInt32Array
var wp_hard: PackedInt32Array
var wp_range: PackedInt32Array
var wp_min: PackedInt32Array
var wp_reload: PackedInt32Array
var wp_proj: PackedInt32Array
var wp_speed: PackedInt32Array
var wp_splash: PackedInt32Array
var wp_salvo: PackedInt32Array
var wp_scatter: PackedInt32Array
var tr_inf: PackedInt32Array
var tr_veh: PackedInt32Array
var tr_arm: PackedInt32Array
var tr_conceal: PackedInt32Array
var tr_build: PackedByteArray

var _pending: Array = []
var _pf: Pathfinder
var _rng: int = 12345
var _seq: int = 0
var _power_dirty: bool = true
var _path_budget: int = 0
var _march_seq: int = 0          ## The last march number given out.
var _step_i: int = MAX_UNITS     ## The unit having its turn this tick: those after it have theirs still to come.
var _pull_depth: int = 0
var _tx: int = 0
var _ty: int = 0
var _vis_cache: Dictionary = {}
var _u_seen: Array[PackedInt32Array] = []  ## Cells each unit sees, as (cell, bits) pairs.
var _b_seen: Array[PackedInt32Array] = []
var _u_seen_key: PackedInt32Array
var _b_seen_key: PackedInt32Array
var _scratch: PackedByteArray
var _unit_scan: int = 0
var _fields: Array = []  ## Flow fields: null or {dist, heap, kind, done}.
var fields_made: int = 0


func _init(map_data: MapData, sides: int, teams: PackedInt32Array = [], parties: PackedInt32Array = []) -> void:
	map = map_data
	w = map.w
	h = map.h
	n_sides = sides
	terrain = map.terrain.duplicate()
	height = map.height.duplicate()
	_load_tables()
	var n := w * h
	cost_inf.resize(n)
	cost_veh.resize(n)
	occ_unit.resize(n)
	inf_at.resize(n * INF_SLOTS)
	inf_n.resize(n)
	occ_bld.resize(n)
	_scratch.resize(n)
	for i in n:
		var t := terrain[i]
		cost_inf[i] = 0 if tr_inf[t] < 0 else 3 + tr_inf[t]
		cost_veh[i] = 0 if tr_veh[t] < 0 else 3 + tr_veh[t] - (Tables.ROAD_VEH_BONUS if t == Tables.T_ROAD or t == Tables.T_BRIDGE else 0)
	_pf = Pathfinder.new(w, h)
	los_low.resize(n)
	los_high.resize(n)
	_los_none.resize(n)
	for i in n:
		var blocks: int = Tables.TERRAIN[terrain[i]]["blocks"]
		los_low[i] = Tables.LOS_UPHILL if height[i] > 0 else blocks
		los_high[i] = blocks if height[i] > 0 else 0
	for i in MAX_UNITS:
		_u_seen.append(PackedInt32Array())
	for i in MAX_BLDS:
		_b_seen.append(PackedInt32Array())
	_u_seen_key.resize(MAX_UNITS)
	_b_seen_key.resize(MAX_BLDS)

	s_team.resize(sides); s_party.resize(sides); s_money.resize(sides); s_supply.resize(sides)
	s_used.resize(sides); s_units.resize(sides); s_income_pct.resize(sides); s_alert_tick.resize(sides)
	s_dmg_pct.resize(sides); s_prod_pct.resize(sides); s_built.resize(sides); s_lost.resize(sides); s_kills.resize(sides); s_earned.resize(sides); s_last_pay.resize(sides)
	s_alive.resize(sides); s_short.resize(sides)
	s_life.resize(sides); s_kill_value.resize(sides); s_lost_value.resize(sides)
	for s in sides:
		s_team[s] = teams[s] if s < teams.size() else s
		s_party[s] = parties[s] if s < parties.size() else s % Parties.LIST.size()
		s_money[s] = Tables.START_MONEY
		s_income_pct[s] = 100
		s_dmg_pct[s] = 100
		s_prod_pct[s] = 100
		s_alive[s] = 1
		s_alert_tick[s] = -1000
		n_teams = maxi(n_teams, s_team[s] + 1)
		var mods: PackedInt32Array = []
		mods.resize(Tables.M_COUNT)
		s_mods.append(mods)
		var res: PackedByteArray = []
		res.resize(Tables.RESEARCH.size())
		s_research.append(res)
		var ab: PackedByteArray = []
		ab.resize(Tables.BUILDINGS.size())
		ab.fill(1)
		s_allow_bld.append(ab)
		var au: PackedByteArray = []
		au.resize(Tables.UNITS.size())
		au.fill(1)
		s_allow_unit.append(au)
		var ar: PackedByteArray = []
		ar.resize(Tables.RESEARCH.size())
		ar.fill(1)
		s_allow_res.append(ar)
	for t in n_teams:
		var g: PackedByteArray = []
		g.resize(n)
		vis.append(g)
		intel.append(Intel.new(t))

	u_hp.resize(MAX_UNITS); u_gen.resize(MAX_UNITS); u_side.resize(MAX_UNITS); u_cls.resize(MAX_UNITS)
	u_x.resize(MAX_UNITS); u_y.resize(MAX_UNITS); u_px.resize(MAX_UNITS); u_py.resize(MAX_UNITS)
	u_move_t.resize(MAX_UNITS); u_move_total.resize(MAX_UNITS); u_dir.resize(MAX_UNITS); u_order.resize(MAX_UNITS)
	u_dx.resize(MAX_UNITS); u_dy.resize(MAX_UNITS); u_gx.resize(MAX_UNITS); u_gy.resize(MAX_UNITS)
	u_hx.resize(MAX_UNITS); u_hy.resize(MAX_UNITS); u_target.resize(MAX_UNITS); u_tgen.resize(MAX_UNITS)
	u_cool.resize(MAX_UNITS); u_burst.resize(MAX_UNITS); u_wait.resize(MAX_UNITS); u_stuck.resize(MAX_UNITS)
	u_need.resize(MAX_UNITS); u_avoid.resize(MAX_UNITS); u_chase.resize(MAX_UNITS)
	u_field.resize(MAX_UNITS); u_ofield.resize(MAX_UNITS); u_slot.resize(MAX_UNITS); u_pslot.resize(MAX_UNITS); u_prem.resize(MAX_UNITS)
	u_march.resize(MAX_UNITS); u_slow.resize(MAX_UNITS); u_press.resize(MAX_UNITS); u_crept.resize(MAX_UNITS); u_settle.resize(MAX_UNITS)
	u_field.fill(-1)
	u_ofield.fill(-1)
	u_script.resize(MAX_UNITS)
	u_retry.resize(MAX_UNITS)
	u_best.resize(MAX_UNITS)
	u_retry_at.resize(MAX_UNITS)
	u_reach.resize(MAX_UNITS)
	u_cbest.resize(MAX_UNITS)
	u_cfail.resize(MAX_UNITS)
	u_noacq.resize(MAX_UNITS)
	u_slack.resize(MAX_UNITS)
	u_slack.fill(2)
	u_ax.resize(MAX_UNITS)
	u_ay.resize(MAX_UNITS)
	u_ar.resize(MAX_UNITS)
	u_ignore.resize(MAX_UNITS)
	u_ignore.fill(-1)
	u_ignore_until.resize(MAX_UNITS)
	u_still.resize(MAX_UNITS)
	u_aim_x.resize(MAX_UNITS); u_aim_y.resize(MAX_UNITS); u_pi.resize(MAX_UNITS); u_dep.resize(MAX_UNITS)
	for i in MAX_UNITS:
		u_path.append(PackedInt32Array())

	b_hp.resize(MAX_BLDS); b_gen.resize(MAX_BLDS); b_side.resize(MAX_BLDS); b_type.resize(MAX_BLDS)
	b_x.resize(MAX_BLDS); b_y.resize(MAX_BLDS); b_prog.resize(MAX_BLDS); b_done.resize(MAX_BLDS)
	b_powered.resize(MAX_BLDS); b_seq.resize(MAX_BLDS); b_cool.resize(MAX_BLDS); b_target.resize(MAX_BLDS)
	b_tgen.resize(MAX_BLDS); b_work.resize(MAX_BLDS); b_paid.resize(MAX_BLDS); b_paid_amt.resize(MAX_BLDS); b_rx.resize(MAX_BLDS)
	b_ry.resize(MAX_BLDS); b_aim_x.resize(MAX_BLDS); b_aim_y.resize(MAX_BLDS)
	for i in MAX_BLDS:
		b_queue.append(PackedInt32Array())

	p_t.resize(MAX_PROJ); p_w.resize(MAX_PROJ); p_side.resize(MAX_PROJ); p_tx.resize(MAX_PROJ)
	p_ty.resize(MAX_PROJ); p_ref.resize(MAX_PROJ); p_gen.resize(MAX_PROJ); p_src.resize(MAX_PROJ)
	p_bonus.resize(MAX_PROJ)


func _load_tables() -> void:
	for u: Dictionary in Tables.UNITS:
		uc_kind.append(u["kind"]); uc_cost.append(u["cost"]); uc_time.append(u["time"]); uc_hp.append(u["hp"])
		uc_arm.append(u["armour"]); uc_period.append(u["period"]); uc_sight.append(u["sight"])
		uc_weapon.append(u["weapon"]); uc_at.append(u["at"]); uc_needs.append(u["needs"])
		uc_deploy.append(u["deploy"]); uc_crush.append(1 if u["crush"] else 0)
	for b: Dictionary in Tables.BUILDINGS:
		bc_cost.append(b["cost"]); bc_time.append(b["time"]); bc_hp.append(b["hp"]); bc_size.append(b["size"])
		bc_energy.append(b["energy"]); bc_sight.append(b["sight"]); bc_weapon.append(b["weapon"]); bc_needs.append(b["needs"])
	for wp: Dictionary in Tables.WEAPONS:
		wp_soft.append(wp["soft"]); wp_hard.append(wp["hard"]); wp_range.append(wp["range"]); wp_min.append(wp["min"])
		wp_reload.append(wp["reload"]); wp_proj.append(wp["proj"]); wp_speed.append(wp["speed"])
		wp_splash.append(wp["splash"]); wp_salvo.append(wp["salvo"]); wp_scatter.append(wp["scatter"])
	for t: Dictionary in Tables.TERRAIN:
		tr_inf.append(t["inf"]); tr_veh.append(t["veh"]); tr_arm.append(t["armour"])
		tr_conceal.append(t["conceal"]); tr_build.append(1 if t["build"] else 0)


# --- Setup -------------------------------------------------------------------

## Standard start: a High Command and the same mixed company
## (Tables.START_ARMY) for every side, formed up in front of it: infantry in
## the front rows, vehicles behind.
func setup_skirmish() -> void:
	for s in n_sides:
		var c: Vector2i = map.starts[s]
		var b := add_building(s, Tables.B_HQ, c.x - 1, c.y - 1, true)
		var toward := Vector2i(signi(w / 2 - c.x), signi(h / 2 - c.y))
		if toward == Vector2i.ZERO:
			toward = Vector2i(1, 0)
		var perp := Vector2i(-toward.y, toward.x)
		if perp == Vector2i.ZERO:
			perp = Vector2i(0, 1)
		b_rx[b] = c.x + toward.x * 4
		b_ry[b] = c.y + toward.y * 4
		var foot := 0
		var veh := 0
		for cls: int in Tables.START_ARMY:
			var at: Vector2i
			if uc_kind[cls] == Tables.KIND_VEH:
				at = c + toward * 2 + perp * (veh * 2 - 2)
				veh += 1
			else:
				# Four soldiers to a cell: a tight block, each still its own unit.
				var q := foot / INF_SLOTS
				at = c + toward * (4 + q / 3) + perp * (q % 3 - 1)
				foot += 1
			add_unit(s, cls, at.x, at.y)
	_recompute_power()
	_update_vision()


## Gives one side the forward posts the map marks: an outer line at the
## crossings, a middle ring of small bases, and guns around its High Command.
func setup_fortress(side: int) -> void:
	var c: Vector2i = map.starts[side]
	var d := Vector2i(signi(w / 2 - c.x), signi(h / 2 - c.y))
	var perp := Vector2i(d.y, -d.x)
	for post: Dictionary in map.outposts:
		var p := Vector2i(post["x"], post["y"])
		var tier: int = post["tier"]
		match tier:
			1:
				_drop(side, Tables.B_BUNKER, p)
				for k in [-3, -2, -1, 1, 2, 3]:
					_drop(side, Tables.B_WALL, p + d * 2 + perp * k)
				if post.get("main", false):
					_drop(side, Tables.B_TURRET, p - d + perp * 2)
					_drop(side, Tables.B_BUNKER, p - d - perp * 3)
			2, 3, 4:
				_drop(side, Tables.B_POWER, p)
				_drop(side, Tables.B_BUNKER, p + d * 3 + perp)
				_drop(side, Tables.B_TURRET, p + d * 3 - perp * 2)
				if tier == 3:
					_drop(side, Tables.B_BARRACKS, p + perp * 4)
					_drop(side, Tables.B_POST, p - perp * 4)
				elif tier == 4:
					_drop(side, Tables.B_WORKS, p + perp * 4)
					_drop(side, Tables.B_POST, p - perp * 4)
			5:
				_drop(side, Tables.B_TURRET, p)
				_drop(side, Tables.B_TOWER, p - d * 2)
	_drop(side, Tables.B_POWER, c - d * 4 - perp * 3)
	_drop(side, Tables.B_POWER, c - d * 4 + perp * 3)
	_drop(side, Tables.B_BUNKER, c + d * 5 + perp * 4)
	_drop(side, Tables.B_BUNKER, c + d * 5 - perp * 4)
	_drop(side, Tables.B_TURRET, c + d * 6)
	_recompute_power()
	_update_vision()


## Places a finished building on the nearest clear, level ground.
func _drop(side: int, type: int, at: Vector2i) -> int:
	var size := bc_size[type]
	for r in 5:
		for yy in range(at.y - r, at.y + r + 1):
			for xx in range(at.x - r, at.x + r + 1):
				if maxi(absi(xx - at.x), absi(yy - at.y)) != r:
					continue
				var ok := xx >= 0 and yy >= 0 and xx + size <= w and yy + size <= h
				if ok:
					for cy in range(yy, yy + size):
						for cx in range(xx, xx + size):
							if not cell_buildable(cx, cy) or height[cy * w + cx] != height[yy * w + xx]:
								ok = false
				if ok:
					return add_building(side, type, xx, yy, true)
	return -1


## The human side's economy at an opponent level.
func set_player_level(side: int, level: int) -> void:
	s_income_pct[side] = int(Tables.AI_LEVELS[level]["player_income"])
	s_money[side] = int(Tables.AI_LEVELS[level]["player_start"])


func add_ai(side: int, level: int) -> void:
	var ai := SkirmishAI.new(side, level, self)
	s_dmg_pct[side] = int(Tables.AI_LEVELS[level]["damage"])
	s_prod_pct[side] = int(Tables.AI_LEVELS[level].get("production", 100))
	s_income_pct[side] = int(Tables.AI_LEVELS[level]["income"])
	ais.append(ai)


func add_unit(side: int, cls: int, x: int, y: int) -> int:
	var c := free_cell_near(x, y, uc_kind[cls], 8)
	if c < 0:
		return -1
	var i := -1
	for k in MAX_UNITS:
		var j := (_unit_scan + k) % MAX_UNITS
		if u_hp[j] <= 0:
			i = j
			break
	if i < 0:
		return -1
	_unit_scan = (i + 1) % MAX_UNITS
	u_top = maxi(u_top, i + 1)
	u_hp[i] = uc_hp[cls]
	u_gen[i] += 1
	u_side[i] = side
	u_cls[i] = cls
	u_x[i] = c % w
	u_y[i] = c / w
	u_px[i] = u_x[i]
	u_py[i] = u_y[i]
	u_move_t[i] = 0
	u_move_total[i] = 1
	u_dir[i] = 2 if s_team[side] == 0 else 6
	u_order[i] = O_IDLE
	u_hx[i] = u_x[i]
	u_hy[i] = u_y[i]
	u_target[i] = -1
	u_cool[i] = 0
	u_burst[i] = 0
	u_wait[i] = 0
	u_stuck[i] = 0
	u_need[i] = 0
	u_avoid[i] = 0
	u_chase[i] = 0
	u_pi[i] = 0
	u_prem[i] = 0
	u_march[i] = 0
	u_slow[i] = 0
	u_press[i] = 0
	u_crept[i] = 0
	u_settle[i] = 0
	u_dep[i] = 0
	u_field[i] = -1
	u_ofield[i] = -1
	u_path[i] = PackedInt32Array()
	_occupy(i, c)
	u_pslot[i] = u_slot[i]
	s_units[side] += 1
	return i


# --- Who stands where ----------------------------------------------------------

## Whether a unit of this kind can step into a cell (buildings and ground
## aside): a vehicle needs it empty, a soldier needs no vehicle there and a
## free place.
func room_for(kind: int, c: int) -> bool:
	if occ_unit[c] != 0:
		return false
	return inf_n[c] < INF_SLOTS if kind == Tables.KIND_INF else inf_n[c] == 0


func cell_has_unit(c: int) -> bool:
	return occ_unit[c] != 0 or inf_n[c] != 0


## A unit in a cell, the vehicle if there is one: id + 1, or 0.
func unit_in(c: int) -> int:
	if occ_unit[c] != 0:
		return occ_unit[c]
	if inf_n[c] == 0:
		return 0
	for k in INF_SLOTS:
		var o := inf_at[c * INF_SLOTS + k]
		if o != 0:
			return o
	return 0


## Every unit in a cell: ids + 1.
func units_in(c: int) -> PackedInt32Array:
	var out: PackedInt32Array = []
	if occ_unit[c] != 0:
		out.append(occ_unit[c])
	if inf_n[c] != 0:
		for k in INF_SLOTS:
			var o := inf_at[c * INF_SLOTS + k]
			if o != 0:
				out.append(o)
	return out


## Puts a unit into cell c (its u_x, u_y already say c). A soldier takes the
## free place nearest where it stood, so it walks the shortest way in.
func _occupy(i: int, c: int) -> void:
	if uc_kind[u_cls[i]] != Tables.KIND_INF:
		occ_unit[c] = i + 1
		return
	var rx := (u_px[i] - c % w) * 4 + SLOT_X[u_pslot[i]]
	var ry := (u_py[i] - c / w) * 4 + SLOT_Y[u_pslot[i]]
	var best := -1
	var best_d := 1 << 30
	if u_march[i] != 0 and inf_at[c * INF_SLOTS + u_pslot[i]] == 0:
		# On a march he keeps his place in the cell, so the body moves whole.
		best = u_pslot[i]
		best_d = 0
	for k in INF_SLOTS:
		if best_d == 0:
			break
		if inf_at[c * INF_SLOTS + k] != 0:
			continue
		var d := (rx - SLOT_X[k]) * (rx - SLOT_X[k]) + (ry - SLOT_Y[k]) * (ry - SLOT_Y[k])
		if d < best_d:
			best_d = d
			best = k
	if best < 0:
		best = 0  # Never happens when room_for was asked first.
	inf_at[c * INF_SLOTS + best] = i + 1
	inf_n[c] += 1
	u_slot[i] = best


## Takes a unit out of the cell it stands in.
func _vacate(i: int) -> void:
	var c := u_y[i] * w + u_x[i]
	if uc_kind[u_cls[i]] != Tables.KIND_INF:
		if occ_unit[c] == i + 1:
			occ_unit[c] = 0
		return
	var k := c * INF_SLOTS + u_slot[i]
	if inf_at[k] == i + 1:
		inf_at[k] = 0
		inf_n[c] -= 1


## Moves a unit one cell, keeping who-stands-where in step.
func _shift(i: int, n: int) -> void:
	_vacate(i)
	u_px[i] = u_x[i]
	u_py[i] = u_y[i]
	u_pslot[i] = u_slot[i]
	u_x[i] = n % w
	u_y[i] = n / w
	_occupy(i, n)


func add_building(side: int, type: int, x: int, y: int, finished: bool) -> int:
	var b := -1
	for j in MAX_BLDS:
		if b_hp[j] <= 0:
			b = j
			break
	if b < 0:
		return -1
	b_top = maxi(b_top, b + 1)
	var size := bc_size[type]
	b_gen[b] += 1
	b_side[b] = side
	b_type[b] = type
	b_x[b] = x
	b_y[b] = y
	b_done[b] = 1 if finished else 0
	b_prog[b] = bc_time[type] if finished else 0
	b_hp[b] = bc_hp[type] if finished else maxi(1, bc_hp[type] / 10)
	b_powered[b] = 0
	_seq += 1
	b_seq[b] = _seq
	b_cool[b] = 0
	b_target[b] = -1
	b_work[b] = 0
	b_paid[b] = 0
	b_queue[b] = PackedInt32Array()
	var cx := x + size / 2
	var cy := y + size / 2
	b_rx[b] = clampi(cx + signi(w / 2 - cx) * (size + 1), 0, w - 1)
	b_ry[b] = clampi(cy + signi(h / 2 - cy) * (size + 1), 0, h - 1)
	for yy in range(y, y + size):
		for xx in range(x, x + size):
			occ_bld[yy * w + xx] = b + 1
	_power_dirty = true
	return b


# --- Orders ------------------------------------------------------------------

func issue(order: Array) -> void:
	_pending.append(order)


## area: for an attack, the radius of the zone to clear (0: an attack-move
## that fights on the way and stops at the goal, as the opponent uses).
func order_move(side: int, ids: PackedInt32Array, x: int, y: int, attack: bool, area: int = 0) -> void:
	issue([OR_MOVE, side, ids, x, y, 1 if attack else 0, area])


func order_attack(side: int, ids: PackedInt32Array, ref: int) -> void:
	issue([OR_ATTACK, side, ids, ref])


func order_stop(side: int, ids: PackedInt32Array) -> void:
	issue([OR_STOP, side, ids])


func order_build(side: int, type: int, x: int, y: int) -> void:
	issue([OR_BUILD, side, type, x, y])


func order_train(side: int, b: int, cls: int) -> void:
	issue([OR_TRAIN, side, b, cls])


func order_research(side: int, b: int, r: int) -> void:
	issue([OR_RESEARCH, side, b, r])


## item -1 cancels the last thing queued; otherwise the last of that item.
func order_cancel(side: int, b: int, item: int = -1) -> void:
	issue([OR_CANCEL, side, b, item])


func order_sell(side: int, b: int) -> void:
	issue([OR_SELL, side, b])


## Walls along a straight (or diagonal-stepped) line between two cells.
## Each section is paid for as it is placed; cells that cannot take a wall
## are skipped, and the line stops when the money runs out.
func order_wall_line(side: int, x0: int, y0: int, x1: int, y1: int) -> void:
	issue([OR_WALL, side, x0, y0, x1, y1])


## The cells of a line from one cell to another, each touching the last
## (straight or diagonally), at most Tables.WALL_LINE_MAX long.
static func line_cells(x0: int, y0: int, x1: int, y1: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var x := x0
	var y := y0
	while out.size() < Tables.WALL_LINE_MAX:
		out.append(Vector2i(x, y))
		if x == x1 and y == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x += sx
		if e2 <= dx:
			err += dx
			y += sy
	return out


## Move a building to a new site, for Tables.MOVE_PCT of its price.
func order_relocate(side: int, b: int, x: int, y: int) -> void:
	issue([OR_RELOCATE, side, b, x, y])


## Rebuild a ruin where it stands, for Tables.RESTORE_PCT of the price.
func order_restore(side: int, ruin_id: int) -> void:
	issue([OR_RESTORE, side, ruin_id])


func order_rally(side: int, b: int, x: int, y: int) -> void:
	issue([OR_RALLY, side, b, x, y])


## Applies the orders that are waiting, as the next step would before
## anything else: for an order given while the battle stands still (the
## research screen), so what it changes can be shown at once.
func apply_orders() -> void:
	_apply_orders()


func _apply_orders() -> void:
	if _pending.is_empty():
		return
	var list := _pending
	_pending = []
	for o: Array in list:
		if record_orders:
			orders_log.append([tick, o])
		_apply(o)


func _apply(o: Array) -> void:
	var side: int = o[1]
	match int(o[0]):
		OR_MOVE:
			_do_move(side, o[2], clampi(o[3], 0, w - 1), clampi(o[4], 0, h - 1), int(o[5]) != 0, int(o[6]) if o.size() > 6 else 0)
		OR_ATTACK:
			var ref: int = o[3]
			if not ref_alive(ref):
				return
			var at := _ref_cell(ref)
			for i: int in o[2]:
				if _mine(side, i):
					u_order[i] = O_ATTACK
					u_march[i] = 0
					u_crept[i] = 0
					u_field[i] = -1
					u_ofield[i] = -1
					u_target[i] = ref
					u_tgen[i] = ref_gen(ref)
					u_chase[i] = 0
					u_burst[i] = 0
					u_stuck[i] = 0
					u_cbest[i] = 1 << 20
					u_cfail[i] = 0
					u_dx[i] = at.x
					u_dy[i] = at.y
					u_retry[i] = 0
					u_best[i] = 1 << 20
					u_reach[i] = 0
					u_slack[i] = 4
		OR_STOP:
			for i: int in o[2]:
				if _mine(side, i):
					_go_idle(i)
					u_target[i] = -1
		OR_BUILD:
			var type: int = o[2]
			if place_error(side, type, o[3], o[4]) == "":
				s_money[side] -= price_building(side, type)
				_build_at(side, type, o[3], o[4], 0)
		OR_RELOCATE:
			var b: int = o[2]
			if relocate_error(side, b, o[3], o[4]) == "":
				_relocate(side, b, o[3], o[4])
		OR_RESTORE:
			var k := ruin_index(o[2])
			if k >= 0 and restore_error(side, k) == "":
				var r := ruins[k]
				s_money[side] -= restore_cost(k)
				ruins.remove_at(k)
				_build_at(side, int(r["type"]), int(r["x"]), int(r["y"]), Tables.RESTORE_HEAD_PCT)
		OR_TRAIN:
			var b: int = o[2]
			if train_error(side, b, o[3]) == "":
				var q := b_queue[b]
				q.append(o[3])
				b_queue[b] = q
		OR_RESEARCH:
			var b: int = o[2]
			var r: int = o[3]
			if research_error(side, b, r) == "":
				var q := b_queue[b]
				q.append(100 + r)
				b_queue[b] = q
				s_research[side][r] = 1
		OR_CANCEL:
			var b: int = o[2]
			if _my_bld(side, b) and not b_queue[b].is_empty():
				var q := b_queue[b]
				var at := q.size() - 1
				var pick: int = o[3] if o.size() > 3 else -1
				if pick >= 0:
					at = q.rfind(pick)
				if at >= 0:
					var item := q[at]
					if at == 0 and b_paid[b] != 0:
						b_paid[b] = 0
						b_work[b] = 0
						s_money[side] += b_paid_amt[b]
						if item < 100:
							s_units[side] -= 1
					if item >= 100:
						s_research[side][item - 100] = 0
					q.remove_at(at)
					b_queue[b] = q
		OR_SELL:
			var b: int = o[2]
			if _my_bld(side, b):
				var cost := price_building(side, b_type[b])
				s_money[side] += cost if b_done[b] == 0 else cost * Tables.SELL_REFUND_PCT / 100
				_kill_building(b, -1, true)
		OR_WALL:
			var wall_price := price_building(side, Tables.B_WALL)
			for c in line_cells(o[2], o[3], o[4], o[5]):
				if s_money[side] < wall_price:
					break
				if place_error(side, Tables.B_WALL, c.x, c.y) == "":
					s_money[side] -= wall_price
					var wb := add_building(side, Tables.B_WALL, c.x, c.y, false)
					if wb >= 0:
						events.append([EV_PLACED, wb, Tables.B_WALL, side])
		OR_RALLY:
			var b: int = o[2]
			if _my_bld(side, b):
				b_rx[b] = clampi(o[3], 0, w - 1)
				b_ry[b] = clampi(o[4], 0, h - 1)


func _mine(side: int, i: int) -> bool:
	return i >= 0 and i < MAX_UNITS and u_hp[i] > 0 and u_side[i] == side


func _my_bld(side: int, b: int) -> bool:
	return b >= 0 and b < MAX_BLDS and b_hp[b] > 0 and b_side[b] == side


func _do_move(side: int, ids: PackedInt32Array, x: int, y: int, attack: bool, area: int = 0) -> void:
	var list: Array[int] = []
	for i in ids:
		if _mine(side, i):
			list.append(i)
	list.sort_custom(func(a: int, b: int) -> bool:
		var da := (u_x[a] - x) * (u_x[a] - x) + (u_y[a] - y) * (u_y[a] - y)
		var db := (u_x[b] - x) * (u_x[b] - x) + (u_y[b] - y) * (u_y[b] - y)
		return da < db or (da == db and a < b))
	# A goal no unit can reach (across water, inside walls, on rock) becomes
	# the nearest point that can be reached, so the group gets as close as
	# it can. One search per kind of unit, for the player's own orders (an
	# opponent picks reachable goals itself).
	var goal_for := {}
	if not _has_ai(side):
		for i in list:
			var kind := uc_kind[u_cls[i]]
			if not goal_for.has(kind):
				goal_for[kind] = _closest_reachable(kind, u_x[i], u_y[i], x, y)
	# Every clump of close-by units keeps its shape and moves as one body
	# (see _march_plan); their places are spoken for before anyone else is
	# given one. A body keeps its slowest member's pace, and steps off when
	# the members still on a step have finished it (they need not stand).
	var plan := _march_plan(list, x, y, goal_for)
	var taken := {}
	var slowest := {}
	var wait := {}
	var bodies := 0
	for i: int in plan:
		var pc: int = plan[i][0]
		taken[pc] = int(taken.get(pc, 0)) + (1 if uc_kind[u_cls[i]] == Tables.KIND_INF else INF_SLOTS)
		if plan[i][2]:
			var no: int = plan[i][3]
			bodies = maxi(bodies, no + 1)
			slowest[no] = maxi(int(slowest.get(no, 0)), _base_period(i))
			var busy := maxi(1, u_move_t[i])
			if u_dep[i] > 0:
				busy = maxi(busy, (u_dep[i] + 1) / 2 + 1)
			wait[no] = maxi(int(wait.get(no, 1)), mini(busy, MARCH_WAIT))
	# The rest are given places that make one round, tight bundle at the
	# goal (see _pack_plan), goal by goal where kinds of unit differ in it.
	var listed := {}
	for i in list:
		listed[i] = true
	var by_goal := {}
	for i in list:
		if not plan.has(i):
			var ug: int = goal_for.get(uc_kind[u_cls[i]], y * w + x)
			if not by_goal.has(ug):
				var fresh: Array[int] = []
				by_goal[ug] = fresh
			(by_goal[ug] as Array[int]).append(i)
	var seats := {}
	for ug: int in by_goal:
		seats.merge(_pack_plan(by_goal[ug], ug % w, ug / w, taken, listed))
	for i in list:
		var inf := uc_kind[u_cls[i]] == Tables.KIND_INF
		var g: int = goal_for.get(uc_kind[u_cls[i]], y * w + x)
		var c := 0
		if plan.has(i):
			c = plan[i][0]
		elif seats.has(i):
			c = seats[i]
		else:
			c = _dest_near(g % w, g / w, uc_kind[u_cls[i]], taken)
			taken[c] = int(taken.get(c, 0)) + (1 if inf else INF_SLOTS)
		u_march[i] = 0
		u_slow[i] = 0
		u_press[i] = 0
		u_crept[i] = 0
		u_settle[i] = 0
		u_order[i] = O_AMOVE if attack else O_MOVE
		u_dx[i] = c % w
		u_dy[i] = c / w
		u_gx[i] = u_dx[i]
		u_gy[i] = u_dy[i]
		u_need[i] = 1
		u_avoid[i] = 0
		u_target[i] = -1
		u_burst[i] = 0
		u_stuck[i] = 0
		u_wait[i] = 0
		u_field[i] = -1
		u_ofield[i] = -1
		u_retry[i] = 0
		u_best[i] = 1 << 20
		u_retry_at[i] = 0
		u_reach[i] = 0
		u_slack[i] = 2
		u_ax[i] = x
		u_ay[i] = y
		u_ar[i] = area if attack else 0
		if plan.has(i) and plan[i][2]:
			# On the march: its way is known, and it starts this tick.
			u_path[i] = plan[i][1]
			u_pi[i] = 0
			u_need[i] = 0
			u_prem[i] = 0
			var no: int = plan[i][3]
			u_march[i] = _march_seq + 1 + no
			u_slow[i] = int(slowest[no]) - _base_period(i)
			u_retry_at[i] = tick + int(wait[no])
	_march_seq += bodies
	# The rest of a group shares one flow field per kind of unit instead of
	# working out a path each: everyone starts at once and flows round each other.
	for kind in [Tables.KIND_INF, Tables.KIND_VEH]:
		var members: PackedInt32Array = []
		for i in list:
			if uc_kind[u_cls[i]] == kind and not plan.has(i):
				members.append(i)
		if members.size() < FIELD_GROUP:
			continue
		var fg: int = goal_for.get(kind, y * w + x)
		var fid := _new_field(kind, fg % w, fg / w)
		if fid < 0:
			continue
		for i in members:
			u_field[i] = fid
			u_ofield[i] = fid
			u_need[i] = 0
			u_path[i] = PackedInt32Array()
			u_pi[i] = 0


# --- Flow fields -------------------------------------------------------------

## Starts a field of distances to a goal for one kind of unit. It is
## worked out a little each tick, spreading from the goal; a unit can
## follow it as soon as the spread has reached the unit.
func _new_field(kind: int, x: int, y: int) -> int:
	var slot := -1
	for k in _fields.size():
		if _fields[k] == null:
			slot = k
			break
	if slot < 0:
		if _fields.size() >= FIELD_MAX:
			_free_fields()
			for k in _fields.size():
				if _fields[k] == null:
					slot = k
					break
			if slot < 0:
				return -1
		else:
			slot = _fields.size()
			_fields.append(null)
	var goal := _dest_near(x, y, kind, {})
	var dist: PackedInt32Array = []
	dist.resize(w * h)
	dist.fill(FIELD_INF)
	dist[goal] = 0
	var heap: PackedInt64Array = [goal]
	fields_made += 1
	_fields[slot] = {"dist": dist, "heap": heap, "kind": kind, "done": false, "gx": goal % w, "gy": goal / w}
	return slot


## Drops fields that no unit is following or will return to.
func _free_fields() -> void:
	var used := {}
	for i in u_top:
		if u_hp[i] > 0:
			if u_field[i] >= 0:
				used[u_field[i]] = true
			if u_ofield[i] >= 0 and u_order[i] == O_AMOVE:
				used[u_ofield[i]] = true
	for k in _fields.size():
		if _fields[k] != null and not used.has(k):
			_fields[k] = null


func _grow_fields() -> void:
	var budget := FIELD_BUDGET
	var n := w * h
	for f: Variant in _fields:
		if f == null or f["done"]:
			continue
		var dist: PackedInt32Array = f["dist"]
		var heap: PackedInt64Array = f["heap"]
		var cost := cost_inf if int(f["kind"]) == Tables.KIND_INF else cost_veh
		while budget > 0 and not heap.is_empty():
			# Pop the nearest cell.
			var top := heap[0]
			var last := heap[heap.size() - 1]
			heap.resize(heap.size() - 1)
			var size := heap.size()
			if size > 0:
				var hi := 0
				while true:
					var l := hi * 2 + 1
					if l >= size:
						break
					var m := l
					if l + 1 < size and heap[l + 1] < heap[l]:
						m = l + 1
					if heap[m] >= last:
						break
					heap[hi] = heap[m]
					hi = m
				heap[hi] = last
			var c := top % n
			var d := top / n
			if d != dist[c]:
				continue
			budget -= 1
			var cx := c % w
			var cy := c / w
			var step := cost[c]
			for dir in 8:
				var nx := cx + Pathfinder.DX[dir]
				var ny := cy + Pathfinder.DY[dir]
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var ni := ny * w + nx
				if cost[ni] == 0 or occ_bld[ni] != 0:
					continue
				var nd := d + step * 10
				if dir & 1:
					var a := cy * w + nx
					var b := ny * w + cx
					if cost[a] == 0 or occ_bld[a] != 0 or cost[b] == 0 or occ_bld[b] != 0:
						continue
					nd = d + step * 14
				if nd < dist[ni]:
					dist[ni] = nd
					var v := nd * n + ni
					heap.append(v)
					var k := heap.size() - 1
					while k > 0:
						var parent := (k - 1) >> 1
						if heap[parent] <= v:
							break
						heap[k] = heap[parent]
						k = parent
					heap[k] = v
		f["dist"] = dist
		f["heap"] = heap
		if heap.is_empty():
			f["done"] = true
		if budget <= 0:
			break


## One step along the field: to the free neighbour nearest the goal. If
## those are taken, wait a moment, then slip sideways rather than queue.
func _follow_field(i: int) -> void:
	var f: Variant = _fields[u_field[i]]
	var x := u_x[i]
	var y := u_y[i]
	# The field leads to the middle of the group's goal. Near it, or near
	# its own spot, the unit finishes with a short path of its own.
	if f == null or (absi(x - u_gx[i]) <= 3 and absi(y - u_gy[i]) <= 3) or (absi(x - int(f["gx"])) <= 5 and absi(y - int(f["gy"])) <= 5):
		# Close to its own spot: finish with a short path of its own.
		u_field[i] = -1
		u_need[i] = 1
		return
	var dist: PackedInt32Array = f["dist"]
	var c := y * w + x
	var here := dist[c]
	if here == FIELD_INF:
		if f["done"]:
			u_field[i] = -1
			u_need[i] = 1
		return
	var kind := uc_kind[u_cls[i]]
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	var best := -1
	var best_d := here
	var side_cell := -1
	var side_d := here + 30
	for dir in 8:
		var nx := x + Pathfinder.DX[dir]
		var ny := y + Pathfinder.DY[dir]
		if nx < 0 or ny < 0 or nx >= w or ny >= h:
			continue
		var n := ny * w + nx
		if cost[n] == 0 or occ_bld[n] != 0 or not room_for(kind, n):
			continue
		if dir & 1:
			var a := y * w + nx
			var b := ny * w + x
			if cost[a] == 0 or occ_bld[a] != 0 or cost[b] == 0 or occ_bld[b] != 0:
				continue
		var nd := dist[n]
		if nd < best_d:
			best_d = nd
			best = n
		elif nd < side_d:
			side_d = nd
			side_cell = n
	if best >= 0:
		u_stuck[i] = 0
		_step_to(i, best)
		return
	u_wait[i] += 1
	# Held up next to its own spot behind its own group: that is arriving.
	if u_wait[i] > 12 and absi(x - u_dx[i]) <= 3 and absi(y - u_dy[i]) <= 3 and u_target[i] == -1:
		_go_idle(i)
		return
	# Friends standing idle in the way are asked to make room.
	if u_wait[i] > 3:
		var ahead := -1
		var ahead_d := here
		for dir in 8:
			var nx := x + Pathfinder.DX[dir]
			var ny := y + Pathfinder.DY[dir]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var n := ny * w + nx
			if cost[n] != 0 and occ_bld[n] == 0 and dist[n] < ahead_d:
				ahead_d = dist[n]
				ahead = n
		if ahead >= 0:
			_make_way(i, ahead)
	if u_wait[i] > 3 and side_cell >= 0 and u_stuck[i] < 5:
		u_stuck[i] += 1
		_step_to(i, side_cell)
	elif u_wait[i] > 45:
		# Thoroughly boxed in: find a way of its own round the crowd.
		u_field[i] = -1
		u_need[i] = 1
		u_avoid[i] = 1
		u_wait[i] = 0


func _step_to(i: int, n: int) -> void:
	var x := u_x[i]
	var y := u_y[i]
	var nx := n % w
	var ny := n / w
	_shift(i, n)
	u_dir[i] = dir_of(nx - x, ny - y)
	var p := unit_period(i, n, nx != x and ny != y)
	u_move_t[i] = p
	u_move_total[i] = p
	u_wait[i] = 0


func _dest_near(x: int, y: int, kind: int, taken: Dictionary) -> int:
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	for r in 9:
		for yy in range(y - r, y + r + 1):
			if yy < 0 or yy >= h:
				continue
			var edge := yy == y - r or yy == y + r
			var xx := x - r
			while xx <= x + r:
				if xx >= 0 and xx < w:
					var c := yy * w + xx
					var used: int = taken.get(c, 0)
					if cost[c] != 0 and occ_bld[c] == 0 and (used == 0 or (kind == Tables.KIND_INF and used < INF_SLOTS)):
						return c
				xx += 1 if edge or r == 0 else 2 * r
	return y * w + x


# --- Step --------------------------------------------------------------------

func step() -> void:
	events.clear()
	_apply_orders()
	tick += 1
	if tick % 10 == 0 and not ruins.is_empty():
		var k := ruins.size() - 1
		while k >= 0:
			if tick >= int(ruins[k]["until"]):
				ruins.remove_at(k)
			k -= 1
	if _power_dirty:
		_recompute_power()
	if tick % 3 == 0:
		_update_vision()
	if tick % 6 == 0:
		for it in intel:
			it.update(self)
			for item: Array in it.news:
				events.append([EV_INTEL, it.team, item[0], item[1]])
			it.news.clear()
	if tick % Tables.PAYOUT_TICKS == 0:
		_payout()
	# Short of energy, a side's building sites that will need power stand
	# as bare frames until it has enough (power plants and walls still go up).
	for s in n_sides:
		s_short[s] = 1 if energy_demand(s) > s_supply[s] else 0
	for b in b_top:
		if b_hp[b] > 0:
			_step_building(b)
	_path_budget = PATHS_PER_TICK
	while not wrecks.is_empty() and wrecks[0].y <= tick:
		_clear_wreck(wrecks[0].x)
		wrecks.remove_at(0)
	_grow_fields()
	if tick % 64 == 0:
		_free_fields()
	for i in u_top:
		if u_hp[i] > 0:
			_step_i = i
			_step_unit(i)
	_step_i = MAX_UNITS
	for p in MAX_PROJ:
		if p_t[p] > 0:
			p_t[p] -= 1
			if p_t[p] == 0:
				_impact(p)
	if winner_team < 0:
		for ai: SkirmishAI in ais:
			ai.maybe_think(self)
		if mission != null:
			mission.step(self)
		if tick % 10 == 0 and winner_team < 0:
			_check_victory()


## A wreck has gone: vehicles may use the cell again.
func _clear_wreck(c: int) -> void:
	var t := terrain[c]
	cost_veh[c] = 0 if tr_veh[t] < 0 else 3 + tr_veh[t] - (Tables.ROAD_VEH_BONUS if t == Tables.T_ROAD or t == Tables.T_BRIDGE else 0)


## True while a wreck lies on a cell.
func wreck_at(x: int, y: int) -> bool:
	var c := y * w + x
	for wk in wrecks:
		if wk.x == c:
			return true
	return false


func _rand(n: int) -> int:
	_rng = (_rng * 1103515245 + 12345) & 0x7fffffff
	return (_rng >> 8) % n


# --- Economy -----------------------------------------------------------------

func _payout() -> void:
	for s in n_sides:
		var pay := Tables.PAYOUT_BASE * (100 + s_mods[s][Tables.M_PAYOUT_PCT]) / 100 * s_income_pct[s] / 100
		var total := 0
		for b in b_top:
			if b_hp[b] > 0 and b_side[b] == s and b_type[b] == Tables.B_HQ and b_done[b] != 0:
				total += pay
				pay = pay * Tables.PAYOUT_FALLOFF_PCT / 100
		if total > 0:
			s_money[s] = mini(s_money[s] + total, Tables.MONEY_CAP)
			s_earned[s] += total
			s_last_pay[s] = total
			events.append([EV_PAYOUT, s, total])


## What the next payout will be for a side, for the HUD.
func next_payout(s: int) -> int:
	var total := 0
	for share in payout_shares(s):
		total += share
	return total


## What each finished High Command of a side will pay at the next payout:
## the first in full, each further one less. For the HUD.
func payout_shares(s: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var pay := Tables.PAYOUT_BASE * (100 + s_mods[s][Tables.M_PAYOUT_PCT]) / 100 * s_income_pct[s] / 100
	for b in b_top:
		if b_hp[b] > 0 and b_side[b] == s and b_type[b] == Tables.B_HQ and b_done[b] != 0:
			out.append(pay)
			pay = pay * Tables.PAYOUT_FALLOFF_PCT / 100
	return out


## Oldest buildings are powered first; when supply runs short the newest
## switch off. Buildings still under construction draw nothing.
func _recompute_power() -> void:
	_power_dirty = false
	for s in n_sides:
		s_supply[s] = 0
		s_used[s] = 0
	var order: PackedInt64Array = []
	for b in b_top:
		if b_hp[b] <= 0 or b_done[b] == 0:
			continue
		var s := b_side[b]
		if b_type[b] == Tables.B_HQ:
			s_supply[s] += Tables.HQ_POWER
		elif b_type[b] == Tables.B_POWER:
			s_supply[s] += Tables.PLANT_POWER + s_mods[s][Tables.M_PLANT_POWER]
		order.append(b_seq[b] * 1000 + b)
	order.sort()
	for key in order:
		var b := key % 1000
		var s := b_side[b]
		var need := bc_energy[b_type[b]]
		var on := 1
		if s_used[s] + need <= s_supply[s]:
			s_used[s] += need
		else:
			on = 0
		if b_powered[b] != on:
			b_powered[b] = on
			events.append([EV_POWER, b, on])


## A few of a group call out the order they were just given (the view
## shows a speech bubble): the first, the middle and the last of them.
func shout(side: int, ids: PackedInt32Array, kind: int) -> void:
	if ids.is_empty():
		return
	var ev: Array = [EV_SHOUT, side, kind]
	var picks: Array[int] = [0, ids.size() / 2, ids.size() - 1]
	var used := {}
	for k in picks:
		if not used.has(k):
			used[k] = true
			ev.append(ids[k])
	events.append(ev)


## A building site that cannot go on: it will need energy and its side
## is short of it.
func waits_for_power(b: int) -> bool:
	return b_done[b] == 0 and bc_energy[b_type[b]] > 0 and s_short[b_side[b]] != 0


## A building site that cannot go on for now: short of power, or an enemy
## its side can see is within BUILD_CLEAR cells of it.
func site_paused(b: int) -> bool:
	if b_done[b] != 0:
		return false
	return waits_for_power(b) or enemy_near(b_side[b], b_x[b], b_y[b], bc_size[b_type[b]])


## Whether an enemy unit the side can see stands within BUILD_CLEAR cells
## of a size x size block at x, y.
func enemy_near(side: int, x: int, y: int, size: int) -> bool:
	var team := s_team[side]
	if not _vision_ready or team >= vis.size() or vis[team].size() < w * h:
		return false
	var g := vis[team]
	var x0 := x - BUILD_CLEAR
	var x1 := x + size - 1 + BUILD_CLEAR
	var y0 := y - BUILD_CLEAR
	var y1 := y + size - 1 + BUILD_CLEAR
	for i in u_top:
		if u_hp[i] <= 0 or s_team[u_side[i]] == team:
			continue
		var ux := u_x[i]
		var uy := u_y[i]
		if ux < x0 or ux > x1 or uy < y0 or uy > y1:
			continue
		if g[uy * w + ux] & VIS_NOW != 0:
			return true
	return false


## Building needs eyes on the ground and no enemy close: every cell of the
## block in sight now (not in the fog of war), and no enemy the side can
## see within BUILD_CLEAR cells. "" when the ground may be built on.
func sight_error(side: int, x: int, y: int, size: int) -> String:
	var team := s_team[side]
	if _vision_ready and team < vis.size() and vis[team].size() >= w * h:
		var g := vis[team]
		for yy in range(y, y + size):
			for xx in range(x, x + size):
				if g[yy * w + xx] & VIS_NOW == 0:
					return "Out of sight: you cannot build in the fog"
	if enemy_near(side, x, y, size):
		return "Enemy nearby: clear them first"
	return ""


## Energy every finished and unfinished building of a side asks for.
func energy_demand(s: int) -> int:
	var total := 0
	for b in b_top:
		if b_hp[b] > 0 and b_side[b] == s:
			total += bc_energy[b_type[b]]
	return total


# --- Buildings ---------------------------------------------------------------

func _step_building(b: int) -> void:
	var type := b_type[b]
	var side := b_side[b]
	if b_done[b] == 0:
		if site_paused(b):
			return
		var total := bc_time[type]
		var grow := bc_hp[type] * 9 / 10
		for k in 1 + _extra(s_mods[side][Tables.M_BUILD_PCT]):
			if b_prog[b] < total:
				b_hp[b] += grow * (b_prog[b] + 1) / total - grow * b_prog[b] / total
				b_prog[b] += 1
		if b_prog[b] >= total:
			b_done[b] = 1
			_power_dirty = true
			events.append([EV_BUILT, b, type, side])
		return
	# Without power a gun is dark; barracks, factory and lab work at half speed.
	var unpowered := b_powered[b] == 0
	var wid := bc_weapon[type]
	if wid >= 0 and not unpowered:
		var d_range := wp_range[wid] + s_mods[side][Tables.M_DEF_RANGE]
		if b_cool[b] > 0:
			b_cool[b] -= 1
		var tgt := b_target[b]
		var cx := b_x[b]
		var cy := b_y[b]
		if tgt != -1:
			if not _visible_target(s_team[side], tgt, b_tgen[b]) or _range_state(cx, cy, tgt, d_range, wp_min[wid]) != 0:
				tgt = -1
				b_target[b] = -1
		if tgt == -1 and (b + tick) % 4 == 0:
			tgt = _acquire(side, cx, cy, wid, d_range, d_range)
			if tgt != -1:
				b_target[b] = tgt
				b_tgen[b] = ref_gen(tgt)
		if tgt != -1 and b_cool[b] == 0:
			_range_state(cx, cy, tgt, d_range, wp_min[wid])
			b_aim_x[b] = _tx
			b_aim_y[b] = _ty
			_launch(BLD_REF + b, side, wid, cx, cy, tgt, _tx, _ty, 0)
			b_cool[b] = maxi(1, wp_reload[wid] * (100 + s_mods[side][Tables.M_DEF_RELOAD_PCT]) / 100)
	elif type == Tables.B_DEPOT and not unpowered:
		# Retired from the build list; one placed by an old map still heals.
		if tick % Tables.REPAIR_TICKS == 0:
			var r := Tables.REPAIR_RADIUS
			for i in u_top:
				if u_hp[i] > 0 and u_side[i] == side:
					var full := uc_hp[u_cls[i]]
					if u_hp[i] < full and absi(u_x[i] - b_x[b]) <= r and absi(u_y[i] - b_y[b]) <= r:
						u_hp[i] = mini(full, u_hp[i] + maxi(1, full * Tables.REPAIR_PCT / 100))
	var q := b_queue[b]
	if q.is_empty():
		return
	var item := q[0]
	var is_res := item >= 100
	if b_paid[b] == 0:
		var cost: int = research_cost(side, item - 100) if is_res else price_unit(side, item)
		if not is_res and s_units[side] >= unit_cap(side):
			return
		if s_money[side] < cost:
			return
		s_money[side] -= cost
		b_paid[b] = 1
		b_paid_amt[b] = cost
		b_work[b] = 0
		if not is_res:
			s_units[side] += 1
	var need: int = int(Tables.RESEARCH[item - 100]["time"]) if is_res else uc_time[item]
	if b_work[b] < need:
		var speed := 0
		if not is_res:
			speed = s_mods[side][Tables.M_TRAIN_PCT if uc_kind[item] == Tables.KIND_INF else Tables.M_ASSEMBLY_PCT]
		# Units come at the side's production pace (an easier opponent is
		# slower), and at half speed again without power.
		var pace := 100 if is_res else s_prod_pct[side]
		if unpowered:
			pace /= 2
		if pace >= 100 or ((tick + b) * pace / 100) != ((tick + b - 1) * pace / 100):
			b_work[b] += 1 + _extra(speed)
	if b_work[b] < need:
		return
	if is_res:
		var r := item - 100
		_apply_research(side, r)
		events.append([EV_RESEARCHED, side, r])
	else:
		var size := bc_size[type]
		var door_x := b_x[b] + size / 2 + signi(b_rx[b] - b_x[b] - size / 2) * (size / 2 + 1)
		var door_y := b_y[b] + size / 2 + signi(b_ry[b] - b_y[b] - size / 2) * (size / 2 + 1)
		s_units[side] -= 1
		var i := add_unit(side, item, clampi(door_x, 0, w - 1), clampi(door_y, 0, h - 1))
		if i < 0:
			s_units[side] += 1
			return
		s_built[side] += 1
		var ids: PackedInt32Array = [i]
		_do_move(side, ids, b_rx[b], b_ry[b], true)
		events.append([EV_UNIT_READY, i, item, side, b])
	q.remove_at(0)
	b_queue[b] = q
	b_paid[b] = 0
	b_work[b] = 0


func _kill_building(b: int, killer_side: int, quiet: bool = false) -> void:
	var type := b_type[b]
	var side := b_side[b]
	var size := bc_size[type]
	if killer_side >= 0 and not quiet and b_done[b] != 0 and type != Tables.B_WALL and type != Tables.B_TOWER and type != Tables.B_HQ:
		_ruin_seq += 1
		ruins.append({"id": _ruin_seq, "side": side, "type": type, "x": b_x[b], "y": b_y[b], "until": tick + Tables.RUIN_TICKS})
	for yy in range(b_y[b], b_y[b] + size):
		for xx in range(b_x[b], b_x[b] + size):
			occ_bld[yy * w + xx] = 0
	var q := b_queue[b]
	if not q.is_empty():
		if b_paid[b] != 0 and q[0] < 100:
			s_units[side] -= 1
		for item in q:
			if item >= 100:
				s_research[side][item - 100] = 0
	b_queue[b] = PackedInt32Array()
	b_hp[b] = 0
	b_gen[b] += 1
	_power_dirty = true
	events.append([EV_BLD_DIED, b, type, side, b_x[b], b_y[b], quiet])
	if killer_side >= 0:
		s_kills[killer_side] += 1
		if type != Tables.B_WALL:
			s_kill_value[killer_side] += bc_cost[type]
			s_lost_value[side] += bc_cost[type]
			_bounty(killer_side, bc_cost[type], b_x[b], b_y[b], true)


func _bounty(side: int, price: int, x: int, y: int, building: bool = false) -> void:
	var pct := Tables.BOUNTY_ATTACK_PCT
	if building:
		pct = Tables.BOUNTY_BUILDING_PCT
	else:
		# A kill on your own doorstep is defence, and pays less.
		for b in b_top:
			if b_hp[b] > 0 and b_side[b] == side and b_type[b] == Tables.B_HQ:
				if absi(b_x[b] + 1 - x) <= Tables.DEFEND_RADIUS and absi(b_y[b] + 1 - y) <= Tables.DEFEND_RADIUS:
					pct = Tables.BOUNTY_DEFEND_PCT
				break
	var amount := price * pct / 100 * (100 + s_mods[side][Tables.M_BOUNTY_PCT]) / 100
	if amount > 0:
		s_money[side] = mini(s_money[side] + amount, Tables.MONEY_CAP)
		s_earned[side] += amount
		events.append([EV_BOUNTY, side, amount, x, y])


# --- Units -------------------------------------------------------------------

## The High Command fields a set number of units; every finished Command
## Post adds more, up to a ceiling.
func unit_cap(side: int) -> int:
	var cap := Tables.UNIT_CAP + s_mods[side][Tables.M_UNIT_CAP]
	for b in b_top:
		if b_hp[b] > 0 and b_side[b] == side and b_type[b] == Tables.B_POST and b_done[b] != 0:
			cap += Tables.POST_UNIT_CAP
	return mini(cap, Tables.UNIT_CAP_MAX)


## 1 on the ticks where a speed-up of pct percent grants an extra step.
func _extra(pct: int) -> int:
	if pct <= 0:
		return 0
	return 1 if (tick * pct / 100) != ((tick - 1) * pct / 100) else 0


func unit_sight(i: int) -> int:
	var cls := u_cls[i]
	var s := uc_sight[cls]
	if uc_kind[cls] == Tables.KIND_INF:
		s += s_mods[u_side[i]][Tables.M_INF_SIGHT]
	else:
		s += s_mods[u_side[i]][Tables.M_VEH_SIGHT]
	if height[u_y[i] * w + u_x[i]] > 0:
		s += Tables.HIGH_GROUND_SIGHT
	return s


func unit_range(i: int) -> int:
	var cls := u_cls[i]
	var r := wp_range[uc_weapon[cls]]
	if uc_kind[cls] == Tables.KIND_INF:
		r += s_mods[u_side[i]][Tables.M_INF_RANGE]
	elif uc_weapon[cls] == Tables.W_ROCKETS:
		r += s_mods[u_side[i]][Tables.M_ARTY_RANGE]
	return r


func unit_armour(i: int) -> int:
	var cls := u_cls[i]
	var a := uc_arm[cls]
	var mods := s_mods[u_side[i]]
	if uc_kind[cls] == Tables.KIND_INF:
		a += mods[Tables.M_INF_ARMOUR] + tr_arm[terrain[u_y[i] * w + u_x[i]]]
	else:
		a += mods[Tables.M_VEH_ARMOUR]
	return a


## Ticks for unit i to step into a cell. Periods are kept in tenths of a
## tick; the fraction left over is carried to the unit's next step, so
## speeds like 1.6 times foot pace come out exact over a few cells.
func unit_period(i: int, cell: int, diagonal: bool) -> int:
	var cls := u_cls[i]
	var t := terrain[cell]
	var p := uc_period[cls]
	if u_march[i] != 0:
		p += u_slow[i]
	if uc_kind[cls] == Tables.KIND_INF:
		p += 10 * tr_inf[t] + s_mods[u_side[i]][Tables.M_INF_PERIOD]
	else:
		p += 10 * tr_veh[t] + s_mods[u_side[i]][Tables.M_VEH_PERIOD]
	if t == Tables.T_ROAD or t == Tables.T_BRIDGE:
		p = p * Tables.ROAD_SPEED_PCT / 100
	p = maxi(p, 10)
	if diagonal:
		p = (p * 7 + 2) / 5
	var total := p + u_prem[i]
	u_prem[i] = total % 10
	return maxi(total / 10, 1)


func _go_idle(i: int) -> void:
	u_ar[i] = 0
	u_march[i] = 0
	u_field[i] = -1
	u_ofield[i] = -1
	u_order[i] = O_IDLE
	u_hx[i] = u_x[i]
	u_hy[i] = u_y[i]
	u_path[i] = PackedInt32Array()
	u_pi[i] = 0
	u_need[i] = 0
	u_burst[i] = 0


func _step_unit(i: int) -> void:
	if u_cool[i] > 0:
		u_cool[i] -= 1
	if u_move_t[i] > 0:
		u_move_t[i] -= 1
		u_still[i] = 0
	var cls := u_cls[i]
	var side := u_side[i]
	var kind := uc_kind[cls]
	var order := u_order[i]
	var x := u_x[i]
	var y := u_y[i]
	if tick % 20 == 0:
		var regen := s_mods[side][Tables.M_INF_REGEN if kind == Tables.KIND_INF else Tables.M_VEH_REGEN]
		if regen > 0 and u_hp[i] < uc_hp[cls]:
			u_hp[i] = mini(uc_hp[cls], u_hp[i] + regen)

	var tgt := u_target[i]
	if tgt != -1 and not _visible_target(s_team[side], tgt, u_tgen[i]):
		tgt = -1
		_drop_target(i)
		order = u_order[i]
	var wid := uc_weapon[cls]
	var rng := unit_range(i)
	if tgt == -1 and order != O_ATTACK and (i + tick) % 4 == 0 and tick >= u_noacq[i]:
		if order == O_AMOVE and u_ar[i] > 0:
			tgt = _area_pick(i, rng)
		elif order != O_MOVE:
			tgt = _acquire(side, x, y, wid, maxi(unit_sight(i), rng), rng, _ignored(i))
		elif u_cool[i] == 0 and uc_deploy[cls] == 0:
			tgt = _acquire(side, x, y, wid, rng, rng, _ignored(i))
		if tgt != -1:
			u_target[i] = tgt
			u_tgen[i] = ref_gen(tgt)
			u_chase[i] = 0
			u_cbest[i] = 1 << 20
			u_cfail[i] = 0
			u_crept[i] = 0

	var hold := false
	if tgt != -1:
		var st := _range_state(x, y, tgt, rng, wp_min[wid])
		if order == O_ATTACK:
			# Where it was last seen: if it is lost, the unit goes on there.
			u_dx[i] = _tx
			u_dy[i] = _ty
		if st == 0:
			u_still[i] = 0
		if st == 0:
			if order != O_MOVE:
				hold = true
				if u_press[i] >= tick and u_move_t[i] == 0 and _press_forward(i):
					return
			var ready := true
			if uc_deploy[cls] > 0:
				if u_move_t[i] == 0 and hold and u_dep[i] < uc_deploy[cls]:
					u_dep[i] += 1
				ready = u_dep[i] >= uc_deploy[cls]
			if ready and (u_move_t[i] == 0 or order == O_MOVE) and u_cool[i] == 0:
				_unit_fire(i, tgt, wid)
		elif order == O_MOVE or (st == 2 and order != O_ATTACK):
			u_target[i] = -1
			u_burst[i] = 0
			if order != O_MOVE:
				_drop_target(i)
		elif st == 2:
			hold = true
		else:
			var give_up := false
			if order == O_IDLE:
				give_up = absi(x - u_hx[i]) > Tables.LEASH or absi(y - u_hy[i]) > Tables.LEASH
			elif order == O_AMOVE:
				if u_ar[i] > 0 and _in_zone(i, _tx, _ty, 2):
					give_up = false
				else:
					give_up = absi(_tx - x) > rng + 6 or absi(_ty - y) > rng + 6
			if give_up:
				_drop_target(i)
			else:
				# Chasing without getting anywhere (no way there, a jam, out of
				# reach): give that target up for a while rather than stand.
				if u_move_t[i] == 0:
					u_still[i] += 1
				if u_still[i] > 50:
					u_still[i] = 0
					_ignore(i, tgt)
					_drop_target(i)
					u_chase[i] = 8
				u_chase[i] -= 1
				if u_target[i] == -1:
					pass
				elif u_chase[i] <= 0:
					u_chase[i] = 8
					# A target it cannot get any closer to (across water, behind
					# walls, past a jam) is let go for a while: the unit goes on
					# with its order instead of standing at the edge.
					var gap := maxi(absi(_tx - x), absi(_ty - y))
					if gap < u_cbest[i]:
						u_cbest[i] = gap
						u_cfail[i] = 0
					elif u_cfail[i] < 250:
						u_cfail[i] += 1
					if u_cfail[i] >= 3:
						_ignore(i, tgt)
						_drop_target(i)
						u_noacq[i] = tick + 10
					elif u_field[i] >= 0 or u_pi[i] >= u_path[i].size() or absi(_tx - u_gx[i]) > 2 or absi(_ty - u_gy[i]) > 2:
						# A new way only when the target has moved on or the old
						# way is used up: a big group chasing one enemy must not
						# queue for paths every second and stand still meanwhile.
						u_gx[i] = _tx
						u_gy[i] = _ty
						u_need[i] = 1
						u_field[i] = -1
	if u_move_t[i] > 0 or hold:
		return
	if u_dep[i] > 0 and (u_need[i] != 0 or u_field[i] >= 0 or u_pi[i] < u_path[i].size()):
		# Packing up before it can drive off.
		u_dep[i] = maxi(0, u_dep[i] - 2)
		return
	_advance(i)


## The unit lost or gave up its target: go back to what it was doing.
func _drop_target(i: int) -> void:
	u_target[i] = -1
	u_burst[i] = 0
	match u_order[i]:
		O_ATTACK:
			# Dead, or out of sight: go on to where it was last seen and fight
			# whatever is there, instead of stopping where the unit stands.
			u_order[i] = O_AMOVE
			u_gx[i] = u_dx[i]
			u_gy[i] = u_dy[i]
			u_need[i] = 1
			u_field[i] = -1
			u_ofield[i] = -1
			u_path[i] = PackedInt32Array()
			u_pi[i] = 0
			u_retry[i] = 0
			u_best[i] = 1 << 20
			u_reach[i] = 0
			u_slack[i] = 4
			u_ax[i] = u_dx[i]
			u_ay[i] = u_dy[i]
			u_ar[i] = 3
		O_AMOVE:
			u_gx[i] = u_dx[i]
			u_gy[i] = u_dy[i]
			if u_ofield[i] >= 0 and u_ofield[i] < _fields.size() and _fields[u_ofield[i]] != null:
				u_field[i] = u_ofield[i]
				u_path[i] = PackedInt32Array()
				u_pi[i] = 0
			else:
				u_need[i] = 1
		O_IDLE:
			if u_x[i] != u_hx[i] or u_y[i] != u_hy[i]:
				u_gx[i] = u_hx[i]
				u_gy[i] = u_hy[i]
				u_need[i] = 1
			else:
				u_path[i] = PackedInt32Array()
				u_pi[i] = 0


func _advance(i: int) -> void:
	if u_need[i] != 0:
		u_march[i] = 0  # On a way of its own from here.
		if _path_budget <= 0 or tick < u_retry_at[i]:
			return
		_path_budget -= 1
		u_field[i] = -1
		_compute_path(i)
	elif u_field[i] >= 0:
		_follow_field(i)
		return
	if u_march[i] != 0 and tick < u_retry_at[i]:
		return  # The body steps off together.
	var path := u_path[i]
	var pi := u_pi[i]
	var order := u_order[i]
	if pi >= path.size():
		if (order == O_MOVE or order == O_AMOVE) and u_target[i] == -1:
			var far := maxi(absi(u_x[i] - u_dx[i]), absi(u_y[i] - u_dy[i]))
			if order == O_AMOVE and far > 2:
				var wall := _barring_wall(i)
				if wall >= 0:
					u_target[i] = BLD_REF + wall
					u_tgen[i] = b_gen[wall]
					u_chase[i] = 0
					return
			# In its zone with enemies still in it: not done, the next target
			# is taken on the next look round.
			if u_ar[i] > 0 and far <= u_ar[i] and _zone_has_work(i):
				return
			# The way ran out short of the goal (a crowd, a search cut short):
			# look again after a pause instead of giving up, as long as it is
			# still getting closer.
			if far > u_slack[i]:
				if far < u_best[i]:
					u_best[i] = far
					u_retry[i] = 0
				# Eight tries with no progress: is the goal there to be reached
				# at all? If it is, a jam (a fight at a bridge, a crowd) will
				# clear, so it keeps its order and looks again every few seconds.
				if u_retry[i] >= 8 and u_reach[i] == 0:
					u_reach[i] = 1 if _reachable(i) else 2
					if u_reach[i] == 2:
						# It cannot be reached: go as close as it can be.
						var kind2 := uc_kind[u_cls[i]]
						var near := _closest_reachable(kind2, u_x[i], u_y[i], u_dx[i], u_dy[i])
						if near != u_y[i] * w + u_x[i]:
							u_dx[i] = near % w
							u_dy[i] = near / w
							u_retry[i] = 0
							u_best[i] = 1 << 20
							u_reach[i] = 1
				# A place it keeps failing to get onto (friends have closed
				# round it): the nearest free one instead.
				if u_retry[i] >= 3 and u_ar[i] == 0 and far <= 6 and _resettle(i):
					return
				if u_retry[i] < 8 or u_reach[i] == 1:
					u_retry[i] = mini(u_retry[i] + 1, 200)
					u_gx[i] = u_dx[i]
					u_gy[i] = u_dy[i]
					u_need[i] = 1
					u_avoid[i] = u_retry[i] % 2
					u_retry_at[i] = tick + mini(3 + u_retry[i] * 4, 30)
					return
			# Near its place but not on it: on to the nearest free one first.
			if far > 0 and u_ar[i] == 0 and _resettle(i):
				return
			# The end of a march: the body closes up round the point.
			if u_march[i] != 0 and u_ar[i] == 0:
				_close_up(i)
				if u_need[i] != 0:
					return
			_go_idle(i)
		return
	var n := path[pi]
	var kind := uc_kind[u_cls[i]]
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	if cost[n] == 0 or occ_bld[n] != 0:
		u_need[i] = 1
		return
	# A tank runs over enemy soldiers in its way.
	if uc_crush[u_cls[i]] != 0 and occ_unit[n] == 0 and inf_n[n] != 0:
		for e in units_in(n):
			if s_team[u_side[e - 1]] != s_team[u_side[i]]:
				_kill_unit(e - 1, u_side[i], -1)
	var o := 0 if room_for(kind, n) else unit_in(n)
	if o != 0 and u_march[i] != 0:
		if _march_pull(i, n):
			o = 0 if room_for(kind, n) else unit_in(n)
		if o != 0 and _march_mate_in(i, n):
			# A mate still finishing its step: it will be gone in a moment.
			return
	if o != 0:
		u_wait[i] += 1
		var limit := 2 if u_move_t[o - 1] == 0 else 6
		if u_wait[i] > limit:
			u_wait[i] = 0
			u_stuck[i] += 1
			# Friends standing idle in the way are asked to make room first.
			_make_way(i, n)
			var close := absi(u_x[i] - u_dx[i]) <= u_slack[i] and absi(u_y[i] - u_dy[i]) <= u_slack[i]
			if close and u_stuck[i] > 2 and (order == O_MOVE or order == O_AMOVE) and u_target[i] == -1 and _resettle(i):
				# Next to its spot and the way is full: round to the nearest free place.
				pass
			elif close and u_stuck[i] > 2 and (order == O_MOVE or order == O_AMOVE):
				# No place nearer to be had: it has arrived.
				u_stuck[i] = 0
				u_path[i] = PackedInt32Array()
				u_pi[i] = 0
				_go_idle(i)
			elif u_stuck[i] % 4 == 0:
				# Look again, round the crowd every other time, straight through
				# the rest, so a crowd that will not part is not a dead end.
				u_need[i] = 1
				u_avoid[i] = 1 if (u_stuck[i] / 4) % 2 == 1 else 0
				u_retry_at[i] = tick + 2 + mini(u_stuck[i], 20)
		return
	var x := u_x[i]
	var y := u_y[i]
	var nx := n % w
	var ny := n / w
	_shift(i, n)
	u_pi[i] = pi + 1
	u_dir[i] = dir_of(nx - x, ny - y)
	var p := unit_period(i, n, nx != x and ny != y)
	u_move_t[i] = p
	u_move_total[i] = p
	u_wait[i] = 0
	if pi + 1 >= path.size():
		u_stuck[i] = 0


## On a march, the mates standing in the cell ahead take their step first
## (each calling on those ahead of it in turn), so the whole body moves in
## the same tick instead of rippling back from the front. Only mates whose
## turn this tick is still to come are called on: no unit steps twice.
func _march_pull(i: int, n: int) -> bool:
	if _pull_depth >= 64:
		return false
	var id := u_march[i]
	var moved := false
	_pull_depth += 1
	for e1 in units_in(n):
		var e := e1 - 1
		# (Its turn is still to come, so one tick left on its step means it
		# is due to step this tick.)
		if e <= _step_i or u_march[e] != id or u_move_t[e] > 1 or u_need[e] != 0 or u_field[e] >= 0 or u_dep[e] > 0:
			continue
		if tick < u_retry_at[e]:
			continue
		if u_pi[e] >= u_path[e].size() or (u_order[e] != O_MOVE and u_target[e] != -1):
			continue
		_advance(e)
		if u_move_t[e] > 0:
			# Its own turn, later this tick, takes one tick off the step.
			u_move_t[e] += 1
			moved = true
	_pull_depth -= 1
	return moved


## Whether a mate on the same march, still going, is in cell n.
func _march_mate_in(i: int, n: int) -> bool:
	var id := u_march[i]
	for e1 in units_in(n):
		var e := e1 - 1
		if u_march[e] == id and (u_order[e] == O_MOVE or u_target[e] == -1):
			return true
	return false


## Close-by units move as one body, standing or already on the move. The
## units ordered are sorted into clumps (each within MARCH_LINK cells of
## another of its clump; of a clump strung out, only its close-packed
## middle counts). Every clump of two or more keeps its shape: the largest
## shifts so that its middle comes to (x, y), and each other one is set
## down whole beside it, on the side it comes from. Returned for each unit
## of a body: [the cell it goes to, the straight way there, whether that
## way is clear, its body's number]. A unit whose place at the far end is
## not open ground is left out (it is sent to the goal the usual way); one
## whose straight way is barred keeps its place and finds its own way to
## it. Nothing is returned for units on their own, a goal out of reach, or
## a selection of which less than half stands in clumps.
func _march_plan(list: Array[int], x: int, y: int, goal_for: Dictionary) -> Dictionary:
	var plan := {}
	if list.size() < 2:
		return plan
	for kind: int in goal_for:
		var g: int = goal_for[kind]
		if maxi(absi(g % w - x), absi(g / w - y)) > 1:
			return plan
	# Clumps: chains of units no more than MARCH_LINK cells apart.
	var at := {}
	for i in list:
		var key := u_y[i] * w + u_x[i]
		if not at.has(key):
			at[key] = []
		(at[key] as Array).append(i)
	var seen := {}
	var bodies: Array = []
	for i in list:
		if seen.has(i):
			continue
		seen[i] = true
		var clump: Array[int] = [i]
		var head := 0
		while head < clump.size():
			var m := clump[head]
			head += 1
			for yy in range(maxi(0, u_y[m] - MARCH_LINK), mini(h, u_y[m] + MARCH_LINK + 1)):
				for xx in range(maxi(0, u_x[m] - MARCH_LINK), mini(w, u_x[m] + MARCH_LINK + 1)):
					for o: int in at.get(yy * w + xx, []):
						if not seen.has(o):
							seen[o] = true
							clump.append(o)
		var core := _march_core(clump)
		# A bundle is a real share of the selection (a quarter at least): a
		# few chance pairs among scattered units are not bundles.
		if core.size() >= maxi(2, (list.size() + 3) / 4) and not _march_line(core) and _march_tight(core):
			var x0 := w
			var x1 := -1
			var y0 := h
			var y1 := -1
			var low := core[0]
			for m in core:
				x0 = mini(x0, u_x[m])
				x1 = maxi(x1, u_x[m])
				y0 = mini(y0, u_y[m])
				y1 = maxi(y1, u_y[m])
				low = mini(low, m)
			var cx := (x0 + x1) / 2
			var cy := (y0 + y1) / 2
			bodies.append({"units": core, "cx": cx, "cy": cy, "low": low,
				"far": (cx - x) * (cx - x) + (cy - y) * (cy - y), "half": maxi(x1 - x0, y1 - y0) / 2 + 1})
	# The largest body takes the goal itself; of equals, the nearer one.
	bodies.sort_custom(func(p: Dictionary, q: Dictionary) -> bool:
		var pn: int = (p["units"] as Array).size()
		var qn: int = (q["units"] as Array).size()
		if pn != qn:
			return pn > qn
		if int(p["far"]) != int(q["far"]):
			return int(p["far"]) < int(q["far"])
		return int(p["low"]) < int(q["low"]))
	var claimed := {}
	var reach := 0
	for no in bodies.size():
		var body: Dictionary = bodies[no]
		var units: Array[int] = body["units"]
		var cx: int = body["cx"]
		var cy: int = body["cy"]
		var dx := x - cx
		var dy := y - cy
		if no > 0:
			# Set down whole beside those already placed: the nearest spot
			# to where it comes from that holds all of it, ring by ring out
			# from the goal (failing that, the spot that holds most of it).
			var best := -1
			var best_n := 0
			var found := false
			for d in range(1, reach + int(body["half"]) + MARCH_RINGS):
				var ring: PackedInt64Array = []
				for yy in range(y - d, y + d + 1):
					if yy < 0 or yy >= h:
						continue
					var edge := yy == y - d or yy == y + d
					var xx := x - d
					while xx <= x + d:
						if xx >= 0 and xx < w:
							ring.append(((xx - cx) * (xx - cx) + (yy - cy) * (yy - cy)) * (w * h) + yy * w + xx)
						xx += 1 if edge else 2 * d
				ring.sort()
				for packed in ring:
					var c := packed % (w * h)
					var fit := _march_fit(units, c % w - cx, c / w - cy, claimed)
					if fit > best_n:
						best_n = fit
						best = c
					if fit == units.size():
						found = true
						break
				if found:
					break
			if best < 0 or best_n * 2 < units.size():
				continue
			dx = best % w - cx
			dy = best / w - cy
		reach = maxi(reach, maxi(absi(cx + dx - x), absi(cy + dy - y)) + int(body["half"]))
		_march_body(units, dx, dy, no, claimed, plan)
	# A selection that is mostly scattered does not march at all: its units
	# come together at the goal one by one first, and march from then on.
	if plan.size() * 2 < list.size():
		return {}
	return plan


## The close-packed part of a clump: the units within the room a clump that
## size takes up standing close (and a little) of its middle. A packed
## clump is all of it; a column strung along a road is only its middle.
func _march_core(clump: Array[int]) -> Array[int]:
	var xs: PackedInt32Array = []
	var ys: PackedInt32Array = []
	var inf := 0
	var veh := 0
	for i in clump:
		xs.append(u_x[i])
		ys.append(u_y[i])
		if uc_kind[u_cls[i]] == Tables.KIND_INF:
			inf += 1
		else:
			veh += 1
	xs.sort()
	ys.sort()
	var mx := xs[xs.size() / 2]
	var my := ys[ys.size() / 2]
	var cells := (inf + INF_SLOTS - 1) / INF_SLOTS + veh
	var reach := 0
	while (2 * reach + 1) * (2 * reach + 1) < cells:
		reach += 1
	reach += MARCH_SLACK
	var core: Array[int] = []
	for i in clump:
		if maxi(absi(u_x[i] - mx), absi(u_y[i] - my)) <= reach:
			core.append(i)
	return core


## Whether the units stand close: in no more cells than they need (four
## soldiers to a cell, a vehicle to itself), give or take one cell in five.
## A body spread thin (soldiers one to a cell, say) is not packed: it
## comes together at the goal first, and marches from then on.
func _march_tight(units: Array[int]) -> bool:
	var cells := {}
	var inf := 0
	var veh := 0
	for i in units:
		cells[u_y[i] * w + u_x[i]] = true
		if uc_kind[u_cls[i]] == Tables.KIND_INF:
			inf += 1
		else:
			veh += 1
	var ideal := (inf + INF_SLOTS - 1) / INF_SLOTS + veh
	return cells.size() <= ideal + maxi(1, ideal / 5)


## Whether the units stand in a line (along a row, a column or a diagonal,
## three cells or more and at least three times as long as wide): a file of
## units is not a packed bundle, and does not march as one.
func _march_line(units: Array[int]) -> bool:
	var cells := {}
	var x0 := 1 << 20
	var x1 := -(1 << 20)
	var y0 := x0
	var y1 := x1
	var u0 := x0
	var u1 := x1
	var v0 := x0
	var v1 := x1
	for i in units:
		var x := u_x[i]
		var y := u_y[i]
		cells[y * w + x] = true
		x0 = mini(x0, x)
		x1 = maxi(x1, x)
		y0 = mini(y0, y)
		y1 = maxi(y1, y)
		u0 = mini(u0, x + y)
		u1 = maxi(u1, x + y)
		v0 = mini(v0, x - y)
		v1 = maxi(v1, x - y)
	if cells.size() < 3:
		return false
	var ex := x1 - x0 + 1
	var ey := y1 - y0 + 1
	var eu := u1 - u0 + 1
	var ev := v1 - v0 + 1
	return mini(ex, ey) * 3 <= maxi(ex, ey) or mini(eu, ev) * 3 <= maxi(eu, ev)


## How many of a body's units would stand on open ground no other body
## has claimed, were the body shifted by (dx, dy).
func _march_fit(units: Array[int], dx: int, dy: int, claimed: Dictionary) -> int:
	var fit := 0
	for i in units:
		var tx := u_x[i] + dx
		var ty := u_y[i] + dy
		if tx < 0 or ty < 0 or tx >= w or ty >= h:
			continue
		var t := ty * w + tx
		var cost := cost_inf if uc_kind[u_cls[i]] == Tables.KIND_INF else cost_veh
		if cost[t] != 0 and occ_bld[t] == 0 and not claimed.has(t):
			fit += 1
	return fit


## Plans one body's shift by (dx, dy): each unit's place and the straight
## way to it (see _march_plan), claiming the places.
func _march_body(units: Array[int], dx: int, dy: int, no: int, claimed: Dictionary, plan: Dictionary) -> void:
	# One line of steps for the whole body, so all turn and step alike.
	var ax := absi(dx)
	var ay := absi(dy)
	var n := maxi(ax, ay)
	var steps: PackedInt32Array = []
	var ex := 0
	var ey := 0
	for k in n:
		ex += ax
		ey += ay
		var stx := 0
		var sty := 0
		if ex * 2 >= n:
			stx = signi(dx)
			ex -= n
		if ey * 2 >= n:
			sty = signi(dy)
			ey -= n
		steps.append(stx)
		steps.append(sty)
	var mine := {}
	for i in units:
		var cost := cost_inf if uc_kind[u_cls[i]] == Tables.KIND_INF else cost_veh
		var cx := u_x[i]
		var cy := u_y[i]
		var tx := cx + dx
		var ty := cy + dy
		if tx < 0 or ty < 0 or tx >= w or ty >= h:
			continue
		var t := ty * w + tx
		if cost[t] == 0 or occ_bld[t] != 0 or claimed.has(t):
			continue
		var path: PackedInt32Array = []
		var clear := true
		for k in n:
			var nx := cx + steps[k * 2]
			var ny := cy + steps[k * 2 + 1]
			var c := ny * w + nx
			if cost[c] == 0 or occ_bld[c] != 0:
				clear = false
				break
			if nx != cx and ny != cy:
				# No cutting a corner, as on any other way.
				var a := cy * w + nx
				var b := ny * w + cx
				if cost[a] == 0 or occ_bld[a] != 0 or cost[b] == 0 or occ_bld[b] != 0:
					clear = false
					break
			path.append(c)
			cx = nx
			cy = ny
		plan[i] = [t, path, clear, no]
		mine[t] = true
	for t: int in mine:
		claimed[t] = true


## A unit's step on open ground, in tenths of a tick.
func _base_period(i: int) -> int:
	var cls := u_cls[i]
	return uc_period[cls] + s_mods[u_side[i]][Tables.M_INF_PERIOD if uc_kind[cls] == Tables.KIND_INF else Tables.M_VEH_PERIOD]


## Whether unit i could reach its goal if no other unit were in the way:
## a full search over the ground and buildings only.
func _reachable(i: int) -> bool:
	var end := _closest_reachable(uc_kind[u_cls[i]], u_x[i], u_y[i], u_dx[i], u_dy[i])
	return maxi(absi(end % w - u_dx[i]), absi(end / w - u_dy[i])) <= 1


## The cell nearest to (gx, gy) that a unit of this kind at (sx, sy) can
## walk to, other units aside: the goal itself when it can be reached.
func _closest_reachable(kind: int, sx: int, sy: int, gx: int, gy: int) -> int:
	gx = clampi(gx, 0, w - 1)
	gy = clampi(gy, 0, h - 1)
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	var g := gy * w + gx
	if cost[g] == 0 or occ_bld[g] != 0:
		# Aimed at rock, water or a building: aim at the open ground beside it.
		g = _open_near(gx, gy, cost, false, sx, sy)
	var empty: PackedByteArray = []
	var path := _pf.find(cost, occ_bld, empty, sx, sy, g % w, g / w, w * h)
	if path.is_empty():
		return g if g == sy * w + sx or maxi(absi(sx - g % w), absi(sy - g / w)) <= 1 else sy * w + sx
	return path[path.size() - 1]


# --- Area assault -------------------------------------------------------------

## Whether a cell lies in unit i's zone, with some margin.
func _in_zone(i: int, x: int, y: int, margin: int) -> bool:
	var r := int(u_ar[i]) + margin
	var dx := x - u_ax[i]
	var dy := y - u_ay[i]
	return dx * dx + dy * dy <= r * r + r


## The enemies unit i's side knows of inside its zone: units in sight now,
## and buildings it has seen (they do not walk away). Walls are left out;
## one barring the way is dealt with when the way runs out. Worked out once
## a tick for each zone and shared by everyone clearing it.
func _zone_known(i: int) -> PackedInt32Array:
	var team := s_team[u_side[i]]
	var key := ((u_ay[i] * w + u_ax[i]) * 32 + int(u_ar[i])) * 8 + team
	if _area_tick != tick:
		_area_tick = tick
		_area_cache.clear()
		_area_load.clear()
		for k in u_top:
			if u_hp[k] > 0 and u_target[k] != -1:
				_area_load[u_target[k]] = int(_area_load.get(u_target[k], 0)) + 1
	if _area_cache.has(key):
		return _area_cache[key]
	var out: PackedInt32Array = []
	var r := int(u_ar[i])
	var r2 := r * r + r
	var cx := u_ax[i]
	var cy := u_ay[i]
	for e in u_top:
		if u_hp[e] <= 0 or s_team[u_side[e]] == team:
			continue
		var dx := u_x[e] - cx
		var dy := u_y[e] - cy
		if dx * dx + dy * dy <= r2 and unit_seen(team, e):
			out.append(e)
	for b in b_top:
		if b_hp[b] <= 0 or s_team[b_side[b]] == team or b_type[b] == Tables.B_WALL:
			continue
		var size := bc_size[b_type[b]]
		var nx := clampi(cx, b_x[b], b_x[b] + size - 1)
		var ny := clampi(cy, b_y[b], b_y[b] + size - 1)
		var dx := nx - cx
		var dy := ny - cy
		if dx * dx + dy * dy <= r2 and vis[team][ny * w + nx] & VIS_EXPLORED != 0:
			out.append(BLD_REF + b)
	_area_cache[key] = out
	return out


## The best target for unit i on an area assault, or -1. Far from the zone
## it only answers what is within its own reach (it does not wander off the
## way after enemies beside it); near the zone it takes what is in the zone.
## Every unit will attack anything (small arms just do very little to armour
## and concrete; sending the right units is the player's job), but given a
## choice it takes what it kills quickest, armed things first and near ones
## next, and leaves a target already drawing enough fire to others.
func _area_pick(i: int, rng: int) -> int:
	var x := u_x[i]
	var y := u_y[i]
	var side := u_side[i]
	var wid := uc_weapon[u_cls[i]]
	var best := -1
	var best_s := -(1 << 30)
	var near_zone := maxi(absi(x - u_ax[i]), absi(y - u_ay[i])) <= int(u_ar[i]) + unit_sight(i)
	var list: PackedInt32Array = _zone_known(i) if near_zone else PackedInt32Array()
	var close := _acquire(side, x, y, wid, rng, rng)
	if close != -1:
		list = list.duplicate()
		list.append(close)
	var skip := _ignored(i)
	for ref in list:
		if ref == skip:
			continue
		var sc := _area_score(i, ref, rng)
		if sc > best_s:
			best_s = sc
			best = ref
	return best if best_s > -(1 << 29) else -1


func _area_score(i: int, ref: int, rng: int) -> int:
	var cls := u_cls[i]
	var wid := uc_weapon[cls]
	var mods := s_mods[u_side[i]]
	var raw := 0
	var armour := 0
	var hp := 0
	var armed := true
	var tx := 0
	var ty := 0
	var crowd := 4
	if ref >= BLD_REF:
		var b := ref - BLD_REF
		raw = wp_hard[wid]
		armour = Tables.BUILDING_ARMOUR + s_mods[b_side[b]][Tables.M_BLD_ARMOUR]
		hp = b_hp[b]
		armed = bc_weapon[b_type[b]] >= 0
		var size := bc_size[b_type[b]]
		tx = clampi(u_x[i], b_x[b], b_x[b] + size - 1)
		ty = clampi(u_y[i], b_y[b], b_y[b] + size - 1)
	else:
		var inf := uc_kind[u_cls[ref]] == Tables.KIND_INF
		raw = wp_soft[wid] if inf else wp_hard[wid]
		armour = unit_armour(ref)
		hp = u_hp[ref]
		tx = u_x[ref]
		ty = u_y[ref]
		if inf:
			crowd = 2
	if uc_kind[cls] == Tables.KIND_INF:
		raw = raw * (100 + mods[Tables.M_INF_DMG_PCT]) / 100
	elif wp_proj[wid] == Tables.P_SHELL or wp_proj[wid] == Tables.P_ROCKET:
		raw = raw * (100 + mods[Tables.M_HEAVY_DMG_PCT]) / 100
	var dmg := Tables.damage(raw, armour) * wp_salvo[wid]
	var shots := (hp + dmg - 1) / maxi(1, dmg)
	var dist := maxi(absi(tx - u_x[i]), absi(ty - u_y[i]))
	var s := 3000 - mini(shots, 120) * 10 - dist * 30
	if armed:
		s += 500
	if dist <= rng:
		s += 200
	var load := int(_area_load.get(ref, 0))
	if u_target[i] == ref:
		load -= 1
	s -= maxi(0, load - crowd) * 150
	return s


## Whether anything this unit has not given up on is still known in its zone.
func _zone_has_work(i: int) -> bool:
	var skip := _ignored(i)
	for ref in _zone_known(i):
		if ref != skip:
			return true
	return false


func _ignored(i: int) -> int:
	return u_ignore[i] if tick < u_ignore_until[i] else -1


func _ignore(i: int, ref: int) -> void:
	u_ignore[i] = ref
	u_ignore_until[i] = tick + 200


## The cell of a unit, or the middle of a building.
func _ref_cell(ref: int) -> Vector2i:
	if ref >= BLD_REF:
		var b := ref - BLD_REF
		var sz := bc_size[b_type[b]]
		return Vector2i(b_x[b] + sz / 2, b_y[b] + sz / 2)
	return Vector2i(u_x[ref], u_y[ref])


func _has_ai(side: int) -> bool:
	for ai: SkirmishAI in ais:
		if ai.side == side:
			return true
	return false


## Unit i is held up at cell c. Any friend standing idle there (no order,
## no target, not moving) steps out of the way: a few cells on in the
## direction i is going, to open ground, so it clears a narrow way by
## leaving out of its far end rather than blocking it.
func _make_way(i: int, c: int) -> void:
	var team := s_team[u_side[i]]
	var who: PackedInt32Array = []
	if occ_unit[c] != 0:
		who.append(occ_unit[c] - 1)
	else:
		for e in units_in(c):
			who.append(e - 1)
	var gx := u_dx[i] - u_x[i]
	var gy := u_dy[i] - u_y[i]
	var len := maxi(1, maxi(absi(gx), absi(gy)))
	for e in who:
		# A friend fighting from where it stands is called to step up.
		if e != i and u_hp[e] > 0 and u_side[e] == u_side[i] and u_target[e] != -1 and u_move_t[e] == 0:
			u_press[e] = tick + PRESS_TICKS
		if e == i or u_hp[e] <= 0 or s_team[u_side[e]] != team or u_order[e] != O_IDLE or u_target[e] != -1:
			continue
		if u_move_t[e] > 0 or u_dep[e] > 0 or u_side[e] != u_side[i]:
			continue
		# Friends already standing where i is going have arrived there: i
		# settles beside them instead of pushing them on.
		if absi(u_x[e] - u_dx[i]) <= 4 and absi(u_y[e] - u_dy[i]) <= 4:
			continue
		var kind := uc_kind[u_cls[e]]
		var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
		var spot := -1
		for k in range(2, 15):
			var sx := u_x[e] + gx * k / len
			var sy := u_y[e] + gy * k / len
			if sx < 0 or sy < 0 or sx >= w or sy >= h:
				break
			var sc := sy * w + sx
			if cost[sc] == 0 or occ_bld[sc] != 0 or not room_for(kind, sc):
				continue
			# Open ground: most of the cells round it free, so it is clear of the way.
			var open := 0
			for dir in 8:
				var ax := sx + Pathfinder.DX[dir]
				var ay := sy + Pathfinder.DY[dir]
				if ax >= 0 and ay >= 0 and ax < w and ay < h and cost[ay * w + ax] != 0 and occ_bld[ay * w + ax] == 0:
					open += 1
			if open >= 6:
				spot = sc
				break
		if spot < 0:
			spot = u_dy[i] * w + u_dx[i]
		var ids: PackedInt32Array = [e]
		_do_move(u_side[e], ids, spot % w, spot / w, false)


## Who will be standing where, as every unit knows of every other: the
## idle where they stand, those on the move at the place they are bound
## for. Cell -> how full (a soldier of `side` counts one, anyone else the
## whole cell); the units in `skip` are left out. Units are given places
## from this, so no two are ever sent to the same one.
func _held_cells(skip: Dictionary, side: int) -> Dictionary:
	var held := {}
	for o in u_top:
		if u_hp[o] <= 0 or skip.has(o):
			continue
		var oc := u_y[o] * w + u_x[o]
		if (u_order[o] == O_MOVE or u_order[o] == O_AMOVE) and u_target[o] == -1:
			oc = u_dy[o] * w + u_dx[o]
		var soldier := uc_kind[u_cls[o]] == Tables.KIND_INF and u_side[o] == side
		held[oc] = int(held.get(oc, 0)) + (1 if soldier else INF_SLOTS)
	return held


## A unit kept off its place (friends stand on it, or in the way) goes
## round whoever stands between; if that fails too, it takes the nearest
## cell to its place that no one stands on or is bound for. So it joins the
## bundle at its edge instead of stopping two cells off, and never takes
## the place of a friend still on the way. SETTLE_TRIES times at most for
## one order; false when it has had them, or stands on the best place
## already.
func _resettle(i: int) -> bool:
	if u_settle[i] >= SETTLE_TRIES:
		return false
	u_settle[i] += 1
	var kind := uc_kind[u_cls[i]]
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	var x := u_x[i]
	var y := u_y[i]
	var here := y * w + x
	var px := u_dx[i]
	var py := u_dy[i]
	var held := _held_cells({i: true}, u_side[i])
	var place := py * w + px
	var mine: int = held.get(place, 0)
	var by_right := mine == 0 or (kind == Tables.KIND_INF and mine < INF_SLOTS)
	if by_right and place != here and u_settle[i] < SETTLE_TRIES:
		# Its place is still its own: round whoever stands between, or a
		# moment's wait for whoever is crossing it.
		var crossed := not room_for(kind, place)
		u_gx[i] = px
		u_gy[i] = py
		u_march[i] = 0
		u_field[i] = -1
		u_need[i] = 1
		u_avoid[i] = 0 if crossed else 1
		u_retry_at[i] = tick + (4 if crossed else 0)
		u_stuck[i] = 0
		u_wait[i] = 0
		return true
	# Its place is another's now, or cannot be got onto: the nearest cell
	# to it that is free, and no one's.
	var best := -1
	for r in range(1, 6):
		var best_d := 1 << 30
		for yy in range(py - r, py + r + 1):
			if yy < 0 or yy >= h:
				continue
			var edge := yy == py - r or yy == py + r
			var xx := px - r
			while xx <= px + r:
				if xx >= 0 and xx < w:
					var c := yy * w + xx
					var used: int = held.get(c, 0)
					if cost[c] != 0 and occ_bld[c] == 0 and (c == here or room_for(kind, c)) and (used == 0 or (kind == Tables.KIND_INF and used < INF_SLOTS)):
						var d := (xx - x) * (xx - x) + (yy - y) * (yy - y)
						if d < best_d:
							best_d = d
							best = c
				xx += 1 if edge else 2 * r
		if best >= 0:
			break
	if best < 0 or best == here:
		return false
	u_dx[i] = best % w
	u_dy[i] = best / w
	u_gx[i] = u_dx[i]
	u_gy[i] = u_dy[i]
	u_march[i] = 0
	u_field[i] = -1
	u_need[i] = 1
	u_avoid[i] = 1
	u_retry_at[i] = tick
	u_stuck[i] = 0
	u_wait[i] = 0
	return true


## Places for units that come together at a goal the usual way (not on a
## march): the cells nearest the goal, as many as the group needs standing
## close (four soldiers to a cell, a vehicle to itself), so it ends as one
## round, tight bundle. Cells where others stand, or are on their way to,
## count as full (or part full, for soldiers joining soldiers): every unit
## knows which place every other is taking. Vehicles take the cells on
## the side the vehicles come from, soldiers theirs. The unit that will
## be there first reserves first and takes the free place nearest the goal:
## the bundle fills from its middle outwards as units arrive, so no one has
## to push through friends already standing. Adds to `taken` and returns unit -> cell; a unit it finds no
## place for is left out.
func _pack_plan(units: Array[int], gx: int, gy: int, taken: Dictionary, listed: Dictionary) -> Dictionary:
	var out := {}
	if units.is_empty():
		return out
	var n_inf := 0
	var n_veh := 0
	var isx := 0
	var isy := 0
	var vsx := 0
	var vsy := 0
	for i in units:
		if uc_kind[u_cls[i]] == Tables.KIND_INF:
			n_inf += 1
			isx += u_x[i]
			isy += u_y[i]
		else:
			n_veh += 1
			vsx += u_x[i]
			vsy += u_y[i]
	# Cells round the goal, nearest first.
	var want := (n_inf + INF_SLOTS - 1) / INF_SLOTS + n_veh
	var rings := 3
	while (2 * rings - 3) * (2 * rings - 3) < want * 2:
		rings += 1
	var n := w * h
	var order: PackedInt64Array = []
	for yy in range(maxi(0, gy - rings), mini(h, gy + rings + 1)):
		for xx in range(maxi(0, gx - rings), mini(w, gx + rings + 1)):
			var c := yy * w + xx
			if occ_bld[c] == 0 and (cost_inf[c] != 0 or cost_veh[c] != 0):
				order.append(((xx - gx) * (xx - gx) + (yy - gy) * (yy - gy)) * n + c)
	order.sort()
	# Only ground joined to the goal: never a place behind a wall or a rock
	# face that happens to be near it.
	var inf_ground := _joined(order, cost_inf, gx, gy, rings) if n_inf > 0 else {}
	var veh_ground := _joined(order, cost_veh, gx, gy, rings) if n_veh > 0 else {}
	# Taken up until there is room for everyone: `room` is the soldiers a
	# cell can still take (a vehicle needs it empty). Places others stand on
	# or are bound for are theirs.
	var held := _held_cells(listed, u_side[units[0]])
	var room := {}
	var both: Array[int] = []
	var inf_only: Array[int] = []
	var veh_only: Array[int] = []
	var inf_only_room := 0
	for packed in order:
		var c := packed % n
		var used: int = int(taken.get(c, 0)) + int(held.get(c, 0))
		var iok := inf_ground.has(c) and used < INF_SLOTS
		var vok := veh_ground.has(c) and used == 0
		if not iok and not vok:
			continue
		room[c] = INF_SLOTS - used
		if iok and vok:
			both.append(c)
		elif iok:
			inf_only.append(c)
			inf_only_room += INF_SLOTS - used
		else:
			veh_only.append(c)
		var veh_more := maxi(0, n_veh - veh_only.size())
		var inf_more := (maxi(0, n_inf - inf_only_room) + INF_SLOTS - 1) / INF_SLOTS
		if veh_more + inf_more <= both.size():
			break
	# Whose cells are whose. Vehicles: the cells only they can use, then of
	# the rest those on the vehicles' side (the outer ones, where soldiers
	# and vehicles come from the same place).
	var veh_cells: Array[int] = []
	for c in veh_only:
		if veh_cells.size() < n_veh:
			veh_cells.append(c)
	var ax := isx * n_veh - vsx * n_inf
	var ay := isy * n_veh - vsy * n_inf
	var ranked: Array = []
	for k in both.size():
		var c := both[k]
		ranked.append([(c % w) * ax + (c / w) * ay, -k, c])
	ranked.sort_custom(func(p: Array, q: Array) -> bool:
		if int(p[0]) != int(q[0]):
			return int(p[0]) < int(q[0])
		return int(p[1]) < int(q[1]))
	var given := {}
	for item: Array in ranked:
		if veh_cells.size() >= n_veh:
			break
		veh_cells.append(int(item[2]))
		given[int(item[2])] = true
	# Soldiers: the cells only they can use and what is left, nearest the
	# goal first, as many as it takes.
	var inf_cells: Array[int] = []
	var seats := 0
	for packed in order:
		if seats >= n_inf:
			break
		var c := packed % n
		if not room.has(c) or given.has(c) or cost_inf[c] == 0 or int(room[c]) <= 0:
			continue
		if veh_only.has(c):
			continue
		inf_cells.append(c)
		seats += int(room[c])
	# Seating: whoever will be there first (by how far off it is and how
	# fast it goes) reserves first, and takes the free place nearest the
	# goal (of equals, the one nearest itself). So the bundle fills from
	# its middle outwards in the order units arrive, each later one finding
	# its place on the outside, where it can be got to.
	var far_first: Array = []
	for i in units:
		var fx := absi(u_x[i] - gx)
		var fy := absi(u_y[i] - gy)
		far_first.append([(10 * maxi(fx, fy) + 4 * mini(fx, fy)) * _base_period(i), i])
	far_first.sort_custom(func(p: Array, q: Array) -> bool:
		if int(p[0]) != int(q[0]):
			return int(p[0]) < int(q[0])
		return int(p[1]) < int(q[1]))
	var veh_free := {}
	for c in veh_cells:
		veh_free[c] = true
	for item: Array in far_first:
		var i: int = item[1]
		var inf := uc_kind[u_cls[i]] == Tables.KIND_INF
		var best := -1
		var best_d := 1 << 30
		for c: int in (inf_cells if inf else veh_cells):
			if inf and int(room[c]) <= 0:
				continue
			if not inf and not veh_free.has(c):
				continue
			var d := ((c % w - gx) * (c % w - gx) + (c / w - gy) * (c / w - gy)) * 65536 				+ mini(65535, (c % w - u_x[i]) * (c % w - u_x[i]) + (c / w - u_y[i]) * (c / w - u_y[i]))
			if d < best_d:
				best_d = d
				best = c
		if best < 0:
			continue
		out[i] = best
		if inf:
			room[best] = int(room[best]) - 1
			taken[best] = int(taken.get(best, 0)) + 1
		else:
			veh_free.erase(best)
			taken[best] = int(taken.get(best, 0)) + INF_SLOTS
	return out


## A body at the end of its march closes up: each of its units, the one
## nearest the point ordered first, takes the free place nearest that point
## if it is nearer than where the march set it down (a place no one stands
## on or is bound for, on ground joined to the point). So a body set down
## beside another closes the gap, one that was not round becomes so, and
## bodies that marched apart end as one close group. Each body does this
## when its own march ends. Called for the first of the body to arrive;
## the rest are dealt with here and their march is over.
func _close_up(i: int) -> void:
	var id := u_march[i]
	var side := u_side[i]
	var gx := clampi(u_ax[i], 0, w - 1)
	var gy := clampi(u_ay[i], 0, h - 1)
	var n := w * h
	var body: Array = []
	var rings := 0
	var any_inf := false
	var any_veh := false
	for o in u_top:
		if u_hp[o] <= 0 or u_march[o] != id or u_side[o] != side:
			continue
		u_march[o] = 0
		# Only those that have arrived, with nothing to shoot at.
		if u_target[o] != -1 or u_need[o] != 0 or u_pi[o] < u_path[o].size() or u_x[o] != u_dx[o] or u_y[o] != u_dy[o]:
			continue
		var fx := absi(u_x[o] - gx)
		var fy := absi(u_y[o] - gy)
		body.append([fx * fx + fy * fy, o])
		rings = maxi(rings, maxi(fx, fy))
		if uc_kind[u_cls[o]] == Tables.KIND_INF:
			any_inf = true
		else:
			any_veh = true
	if body.is_empty() or rings == 0:
		return
	body.sort_custom(func(p: Array, q: Array) -> bool:
		if int(p[0]) != int(q[0]):
			return int(p[0]) < int(q[0])
		return int(p[1]) < int(q[1]))
	var order: PackedInt64Array = []
	for yy in range(maxi(0, gy - rings), mini(h, gy + rings + 1)):
		for xx in range(maxi(0, gx - rings), mini(w, gx + rings + 1)):
			var c := yy * w + xx
			if occ_bld[c] == 0 and (cost_inf[c] != 0 or cost_veh[c] != 0):
				order.append(((xx - gx) * (xx - gx) + (yy - gy) * (yy - gy)) * n + c)
	order.sort()
	var inf_ground := _joined(order, cost_inf, gx, gy, rings) if any_inf else {}
	var veh_ground := _joined(order, cost_veh, gx, gy, rings) if any_veh else {}
	var held := _held_cells({}, side)
	for item: Array in body:
		var o: int = item[1]
		var inf := uc_kind[u_cls[o]] == Tables.KIND_INF
		var own := 1 if inf else INF_SLOTS
		var here := u_y[o] * w + u_x[o]
		held[here] = int(held.get(here, 0)) - own
		var seat := -1
		for packed in order:
			if packed / n >= int(item[0]):
				break
			var c := packed % n
			var used: int = held.get(c, 0)
			if (inf_ground.has(c) and used < INF_SLOTS) if inf else (veh_ground.has(c) and used == 0):
				seat = c
				break
		if seat < 0:
			held[here] = int(held.get(here, 0)) + own
			continue
		held[seat] = int(held.get(seat, 0)) + own
		u_dx[o] = seat % w
		u_dy[o] = seat / w
		u_gx[o] = u_dx[o]
		u_gy[o] = u_dy[o]
		u_path[o] = PackedInt32Array()
		u_pi[o] = 0
		u_field[o] = -1
		u_need[o] = 1
		u_avoid[o] = 0
		u_stuck[o] = 0
		u_wait[o] = 0
		u_retry[o] = 0
		u_best[o] = 1 << 20
		u_retry_at[o] = 0
		u_reach[o] = 0
		u_settle[o] = 0


## The cells of `order` (cells packed with their distance, nearest the goal
## first) that can be walked to from the goal without leaving the square
## of `rings` cells round it: the ground a bundle at the goal can stand on.
func _joined(order: PackedInt64Array, cost: PackedInt32Array, gx: int, gy: int, rings: int) -> Dictionary:
	var out := {}
	var n := w * h
	var start := -1
	for packed in order:
		if cost[packed % n] != 0:
			start = packed % n
			break
	if start < 0:
		return out
	out[start] = true
	var queue: PackedInt32Array = [start]
	var head := 0
	while head < queue.size():
		var c := queue[head]
		head += 1
		var cx := c % w
		var cy := c / w
		for dir in 8:
			var nx := cx + Pathfinder.DX[dir]
			var ny := cy + Pathfinder.DY[dir]
			if nx < 0 or ny < 0 or nx >= w or ny >= h or absi(nx - gx) > rings or absi(ny - gy) > rings:
				continue
			var nc := ny * w + nx
			if out.has(nc) or cost[nc] == 0 or occ_bld[nc] != 0:
				continue
			if nx != cx and ny != cy:
				var a := cy * w + nx
				var b := ny * w + cx
				if cost[a] == 0 or occ_bld[a] != 0 or cost[b] == 0 or occ_bld[b] != 0:
					continue
			out[nc] = true
			queue.append(nc)
	return out


## A unit fighting from where it stands, with a friend held up behind it,
## steps one cell nearer its target so the friend can come up into range
## too: a short move (PRESS_CELLS at most for one target), and only by a
## unit in good health (over PRESS_HEALTH_PCT), so the fresh go forward and
## the hurt stay where they are. Artillery, which fights from afar, never
## does. The unit's order is untouched: when the fight is over it goes on
## to where it was sent (or back to its post). Uses the target cell
## (_tx, _ty) the last _range_state left.
func _press_forward(i: int) -> bool:
	var cls := u_cls[i]
	if u_crept[i] >= PRESS_CELLS or uc_deploy[cls] > 0 or wp_min[uc_weapon[cls]] > 0:
		return false
	if u_hp[i] * 100 <= uc_hp[cls] * PRESS_HEALTH_PCT:
		return false
	var x := u_x[i]
	var y := u_y[i]
	var kind := uc_kind[cls]
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	var best := -1
	var best_d := (x - _tx) * (x - _tx) + (y - _ty) * (y - _ty)
	for dir in 8:
		var nx := x + Pathfinder.DX[dir]
		var ny := y + Pathfinder.DY[dir]
		if nx < 0 or ny < 0 or nx >= w or ny >= h:
			continue
		# Never right up against what it is shooting at.
		if maxi(absi(nx - _tx), absi(ny - _ty)) < 2:
			continue
		var c := ny * w + nx
		if cost[c] == 0 or occ_bld[c] != 0 or not room_for(kind, c):
			continue
		if nx != x and ny != y:
			var a := y * w + nx
			var b := ny * w + x
			if cost[a] == 0 or occ_bld[a] != 0 or cost[b] == 0 or occ_bld[b] != 0:
				continue
		var d := (nx - _tx) * (nx - _tx) + (ny - _ty) * (ny - _ty)
		if d < best_d:
			best_d = d
			best = c
	if best < 0:
		return false
	u_march[i] = 0
	_shift(i, best)
	u_dir[i] = dir_of(best % w - x, best / w - y)
	var p := unit_period(i, best, best % w != x and best / w != y)
	u_move_t[i] = p
	u_move_total[i] = p
	u_crept[i] += 1
	u_press[i] = 0
	# The way it was on no longer starts where it stands.
	if u_field[i] < 0 and u_pi[i] < u_path[i].size():
		u_path[i] = PackedInt32Array()
		u_pi[i] = 0
		u_need[i] = 1
	return true


## A hostile wall right next to a unit that could not reach its goal.
func _barring_wall(i: int) -> int:
	var team := s_team[u_side[i]]
	for yy in range(maxi(0, u_y[i] - 2), mini(h, u_y[i] + 3)):
		for xx in range(maxi(0, u_x[i] - 2), mini(w, u_x[i] + 3)):
			var ob := occ_bld[yy * w + xx]
			if ob != 0 and b_type[ob - 1] == Tables.B_WALL and s_team[b_side[ob - 1]] != team:
				return ob - 1
	return -1


static func dir_of(dx: int, dy: int) -> int:
	if dx == 0 and dy == 0:
		return 0
	# Eight sectors, 0 = +x, turning toward +y.
	var ax := absi(dx)
	var ay := absi(dy)
	if ax * 2 < ay:
		return 2 if dy > 0 else 6
	if ay * 2 < ax:
		return 0 if dx > 0 else 4
	if dx > 0:
		return 1 if dy > 0 else 7
	return 3 if dy > 0 else 5


func _compute_path(i: int) -> void:
	u_need[i] = 0
	var kind := uc_kind[u_cls[i]]
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	var avoid := u_avoid[i] != 0
	u_avoid[i] = 0
	var x := u_x[i]
	var y := u_y[i]
	var gx := clampi(u_gx[i], 0, w - 1)
	var gy := clampi(u_gy[i], 0, h - 1)
	var g := gy * w + gx
	var marked: PackedInt32Array = []
	if avoid:
		for yy in range(maxi(0, y - 7), mini(h, y + 8)):
			for xx in range(maxi(0, x - 7), mini(w, x + 8)):
				var c := yy * w + xx
				var o := unit_in(c)
				if o != 0 and c != y * w + x and u_move_t[o - 1] == 0 and not room_for(kind, c):
					_scratch[c] = 1
					marked.append(c)
	if cost[g] == 0 or occ_bld[g] != 0 or (avoid and _scratch[g] != 0):
		g = _open_near(gx, gy, cost, avoid, x, y)
	var empty: PackedByteArray = []
	# A short hop, or a way round a crowd, never needs a wide search.
	var near := absi(g % w - x) <= 10 and absi(g / w - y) <= 10
	u_path[i] = _pf.find(cost, occ_bld, _scratch if avoid else empty, x, y, g % w, g / w, 500 if (avoid or near) else Pathfinder.MAX_EXPAND)
	u_pi[i] = 0
	for c in marked:
		_scratch[c] = 0


func _open_near(gx: int, gy: int, cost: PackedInt32Array, avoid: bool, x: int, y: int) -> int:
	for r in range(1, 8):
		var best := -1
		var best_d := 1 << 30
		for yy in range(gy - r, gy + r + 1):
			if yy < 0 or yy >= h:
				continue
			for xx in range(gx - r, gx + r + 1):
				if xx < 0 or xx >= w:
					continue
				if maxi(absi(xx - gx), absi(yy - gy)) != r:
					continue
				var c := yy * w + xx
				if cost[c] == 0 or occ_bld[c] != 0 or (avoid and _scratch[c] != 0):
					continue
				var d := (xx - x) * (xx - x) + (yy - y) * (yy - y)
				if d < best_d:
					best_d = d
					best = c
		if best >= 0:
			return best
	return y * w + x


func free_cell_near(x: int, y: int, kind: int, max_r: int) -> int:
	var cost := cost_inf if kind == Tables.KIND_INF else cost_veh
	for r in max_r + 1:
		for yy in range(y - r, y + r + 1):
			if yy < 0 or yy >= h:
				continue
			for xx in range(x - r, x + r + 1):
				if xx < 0 or xx >= w:
					continue
				if maxi(absi(xx - x), absi(yy - y)) != r:
					continue
				var c := yy * w + xx
				if cost[c] != 0 and occ_bld[c] == 0 and room_for(kind, c):
					return c
	return -1


# --- Combat ------------------------------------------------------------------

func ref_alive(ref: int) -> bool:
	if ref < 0:
		return false
	if ref >= BLD_REF:
		return b_hp[ref - BLD_REF] > 0
	return u_hp[ref] > 0


func ref_gen(ref: int) -> int:
	return b_gen[ref - BLD_REF] if ref >= BLD_REF else u_gen[ref]


func ref_side(ref: int) -> int:
	return b_side[ref - BLD_REF] if ref >= BLD_REF else u_side[ref]


func unit_seen(team: int, e: int) -> bool:
	var c := u_y[e] * w + u_x[e]
	var v := vis[team][c]
	if v & VIS_NOW == 0:
		return false
	if uc_kind[u_cls[e]] == Tables.KIND_INF and tr_conceal[terrain[c]] > 0:
		return v & VIS_CLOSE != 0
	return true


func bld_seen(team: int, b: int) -> bool:
	return vis[team][b_y[b] * w + b_x[b]] & VIS_EXPLORED != 0


func _visible_target(team: int, ref: int, gen: int) -> bool:
	if ref >= BLD_REF:
		var b := ref - BLD_REF
		return b_hp[b] > 0 and b_gen[b] == gen and s_team[b_side[b]] != team
	return u_hp[ref] > 0 and u_gen[ref] == gen and s_team[u_side[ref]] != team and unit_seen(team, ref)


## 0 in range, 1 too far, 2 too close. Leaves the aim cell in _tx, _ty.
func _range_state(x: int, y: int, ref: int, rng: int, min_r: int) -> int:
	if ref >= BLD_REF:
		var b := ref - BLD_REF
		var size := bc_size[b_type[b]]
		_tx = clampi(x, b_x[b], b_x[b] + size - 1)
		_ty = clampi(y, b_y[b], b_y[b] + size - 1)
	else:
		_tx = u_x[ref]
		_ty = u_y[ref]
	var r := rng
	if height[y * w + x] > height[_ty * w + _tx]:
		r += Tables.HIGH_GROUND_RANGE
	var d2 := (_tx - x) * (_tx - x) + (_ty - y) * (_ty - y)
	if d2 > r * r + r:
		return 1
	if min_r > 0 and d2 < min_r * min_r:
		return 2
	return 0


## Picks what to shoot: close things first, weighted by how well this
## weapon hurts them, units before buildings.
func _acquire(side: int, x: int, y: int, wid: int, radius: int, _rng_cells: int, skip: int = -1) -> int:
	var team := s_team[side]
	var r2 := radius * radius + radius
	var min_r := wp_min[wid]
	var min2 := min_r * min_r
	var soft := wp_soft[wid] + 1
	var hard := wp_hard[wid] + 1
	var best := -1
	var best_score := 1 << 40
	for e in u_top:
		if u_hp[e] <= 0 or s_team[u_side[e]] == team or e == skip:
			continue
		var dx := u_x[e] - x
		var dy := u_y[e] - y
		var d2 := dx * dx + dy * dy
		if d2 > r2 or d2 < min2:
			continue
		if not unit_seen(team, e):
			continue
		var eff := soft if uc_kind[u_cls[e]] == Tables.KIND_INF else hard
		var score := (d2 + 4) * 64 / eff
		if score < best_score:
			best_score = score
			best = e
	for b in b_top:
		if b_hp[b] <= 0 or s_team[b_side[b]] == team or b_type[b] == Tables.B_WALL or BLD_REF + b == skip:
			continue
		var size := bc_size[b_type[b]]
		var dx := clampi(x, b_x[b], b_x[b] + size - 1) - x
		var dy := clampi(y, b_y[b], b_y[b] + size - 1) - y
		var d2 := dx * dx + dy * dy
		if d2 > r2 or d2 < min2:
			continue
		if vis[team][(y + dy) * w + x + dx] & VIS_NOW == 0:
			continue
		var score := (d2 + 4) * 64 * 3 / hard
		if bc_weapon[b_type[b]] >= 0:
			score /= 4
		if score < best_score:
			best_score = score
			best = BLD_REF + b
	return best


func _unit_fire(i: int, tgt: int, wid: int) -> void:
	var cls := u_cls[i]
	var side := u_side[i]
	var mods := s_mods[side]
	var reload := wp_reload[wid]
	var bonus := 0
	if uc_kind[cls] == Tables.KIND_VEH:
		reload = maxi(1, reload * (100 + mods[Tables.M_VEH_RELOAD_PCT]) / 100)
		if wp_proj[wid] == Tables.P_SHELL or wp_proj[wid] == Tables.P_ROCKET:
			bonus = mods[Tables.M_HEAVY_DMG_PCT]
		if wid == Tables.W_ROCKETS:
			bonus += mods[Tables.M_ARTY_DMG_PCT]
	else:
		reload = maxi(1, reload * (100 + mods[Tables.M_INF_RELOAD_PCT]) / 100)
		bonus = mods[Tables.M_INF_DMG_PCT]
	var salvo := wp_salvo[wid]
	if salvo > 1:
		if u_burst[i] == 0:
			u_burst[i] = salvo
		u_burst[i] -= 1
		u_cool[i] = 3 if u_burst[i] > 0 else reload
	else:
		u_cool[i] = reload
	var tx := _tx
	var ty := _ty
	u_aim_x[i] = tx
	u_aim_y[i] = ty
	if u_move_t[i] == 0:
		u_dir[i] = dir_of(tx - u_x[i], ty - u_y[i])
	var sc := wp_scatter[wid]
	if sc > 0:
		tx = clampi(tx + _rand(sc * 2 + 1) - sc, 0, w - 1)
		ty = clampi(ty + _rand(sc * 2 + 1) - sc, 0, h - 1)
	_launch(i, side, wid, u_x[i], u_y[i], tgt, tx, ty, bonus)


func _launch(src: int, side: int, wid: int, sx: int, sy: int, tgt: int, tx: int, ty: int, bonus: int) -> void:
	var dx := tx - sx
	var dy := ty - sy
	var dist10 := isqrt((dx * dx + dy * dy) * 100)
	var ticks := maxi(1, dist10 / wp_speed[wid])
	events.append([EV_FIRE, src, wid, sx, sy, tx, ty, ticks])
	var slot := -1
	for p in MAX_PROJ:
		if p_t[p] == 0:
			slot = p
			break
	if slot < 0:
		return
	p_t[slot] = ticks
	p_w[slot] = wid
	p_side[slot] = side
	p_tx[slot] = tx
	p_ty[slot] = ty
	p_ref[slot] = tgt
	p_gen[slot] = ref_gen(tgt)
	p_src[slot] = src
	p_bonus[slot] = bonus


static func isqrt(v: int) -> int:
	if v <= 0:
		return 0
	var r := int(sqrt(float(v)))
	while r * r > v:
		r -= 1
	while (r + 1) * (r + 1) <= v:
		r += 1
	return r


func _impact(p: int) -> void:
	var wid := p_w[p]
	var side := p_side[p]
	var tx := p_tx[p]
	var ty := p_ty[p]
	events.append([EV_IMPACT, wid, tx, ty])
	if wp_splash[wid] == 0:
		var ref := p_ref[p]
		if ref_alive(ref) and ref_gen(ref) == p_gen[p]:
			_hurt(ref, wid, 100, side, p_src[p], p_bonus[p])
		return
	var team := s_team[side]
	var hit_blds := {}
	for yy in range(maxi(0, ty - 1), mini(h, ty + 2)):
		for xx in range(maxi(0, tx - 1), mini(w, tx + 2)):
			var pct := 100 if (xx == tx and yy == ty) else wp_splash[wid]
			var c := yy * w + xx
			for o in units_in(c):
				if u_hp[o - 1] > 0 and s_team[u_side[o - 1]] != team:
					_hurt(o - 1, wid, pct, side, p_src[p], p_bonus[p])
			var ob := occ_bld[c]
			if ob != 0 and s_team[b_side[ob - 1]] != team:
				hit_blds[ob - 1] = maxi(pct, hit_blds.get(ob - 1, 0))
	for b: int in hit_blds:
		_hurt(BLD_REF + b, wid, hit_blds[b], side, p_src[p], p_bonus[p])


func _hurt(ref: int, wid: int, pct: int, side: int, src: int, bonus: int) -> void:
	if ref >= BLD_REF:
		var b := ref - BLD_REF
		var bs := b_side[b]
		var raw := wp_hard[wid] * (100 + bonus) / 100 * s_dmg_pct[side] / 100
		var dmg := maxi(1, Tables.damage(raw, Tables.BUILDING_ARMOUR + s_mods[bs][Tables.M_BLD_ARMOUR]) * pct / 100)
		if b_type[b] == Tables.B_WALL:
			dmg = maxi(1, dmg * 100 / (100 + s_mods[bs][Tables.M_WALL_HP_PCT]))
		if b_done[b] == 0:
			# A building site is soft: it takes half as much again (owner, 2026-11-30).
			dmg = dmg * (100 + Tables.SITE_EXTRA_DAMAGE_PCT) / 100
		events.append([EV_HIT, ref, wid, side, mini(dmg, b_hp[b])])
		b_hp[b] -= dmg
		if b_hp[b] <= 0:
			_kill_building(b, side)
			return
		if b_type[b] != Tables.B_WALL and tick - s_alert_tick[bs] > 80:
			s_alert_tick[bs] = tick
			events.append([EV_ALERT, bs, b_x[b], b_y[b]])
			_call_friends(bs, b_x[b], b_y[b], 9, src)
		return
	var e := ref
	var es := u_side[e]
	var cls := u_cls[e]
	var raw2 := (wp_soft[wid] if uc_kind[cls] == Tables.KIND_INF else wp_hard[wid]) * (100 + bonus) / 100 * s_dmg_pct[side] / 100
	var dmg2 := maxi(1, Tables.damage(raw2, unit_armour(e)) * pct / 100)
	events.append([EV_HIT, ref, wid, side, mini(dmg2, u_hp[e])])
	u_hp[e] -= dmg2
	if u_hp[e] <= 0:
		_kill_unit(e, side, wid)
		return
	if src >= 0 and ref_alive(src) and s_team[ref_side(src)] != s_team[es]:
		if u_target[e] == -1 and (u_order[e] == O_IDLE or u_order[e] == O_AMOVE):
			u_target[e] = src
			u_tgen[e] = ref_gen(src)
			u_chase[e] = 0
			u_cbest[e] = 1 << 20
			u_cfail[e] = 0
		if (tick + e) % 5 == 0:
			_call_friends(es, u_x[e], u_y[e], 5, src)
	if tick - s_alert_tick[es] > 150:
		s_alert_tick[es] = tick
		events.append([EV_ALERT, es, u_x[e], u_y[e]])


func _call_friends(side: int, x: int, y: int, radius: int, src: int) -> void:
	if src < 0 or not ref_alive(src):
		return
	var gen := ref_gen(src)
	for i in u_top:
		if u_hp[i] > 0 and u_side[i] == side and u_target[i] == -1 and u_order[i] == O_IDLE:
			if absi(u_x[i] - x) <= radius and absi(u_y[i] - y) <= radius:
				u_target[i] = src
				u_tgen[i] = gen
				u_chase[i] = 0


func _kill_unit(e: int, killer_side: int, wid: int) -> void:
	var side := u_side[e]
	var cls := u_cls[e]
	for it in intel:
		if vis[it.team][u_y[e] * w + u_x[e]] & VIS_NOW != 0:
			it.unit_gone(e)
	_vacate(e)
	u_hp[e] = 0
	u_gen[e] += 1
	u_target[e] = -1
	u_path[e] = PackedInt32Array()
	s_units[side] -= 1
	s_lost[side] += 1
	events.append([EV_UNIT_DIED, e, cls, side, u_x[e], u_y[e], wid])
	if uc_kind[cls] == Tables.KIND_VEH:
		# The wreck bars the way to other vehicles until it is cleared.
		# Soldiers walk round it within the cell.
		var wc := u_y[e] * w + u_x[e]
		if cost_veh[wc] != 0:
			cost_veh[wc] = 0
			wrecks.append(Vector2i(wc, tick + Tables.WRECK_TICKS))
	s_lost_value[side] += uc_cost[cls]
	u_script[e] = 0
	if killer_side >= 0:
		s_kills[killer_side] += 1
		s_kill_value[killer_side] += uc_cost[cls]
		_bounty(killer_side, uc_cost[cls], u_x[e], u_y[e])


# --- Vision ------------------------------------------------------------------

## For a sight radius: every offset in the disc with the offsets a straight
## line crosses to reach it. Flat: dx, dy, bits, n, then n (dx, dy) pairs.
func _vis_rays(r: int) -> PackedInt32Array:
	if _vis_cache.has(r):
		return _vis_cache[r]
	var out: PackedInt32Array = []
	var close := maxi(r - 2, 1)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var d2 := dx * dx + dy * dy
			if d2 > r * r + r:
				continue
			out.append(dx)
			out.append(dy)
			out.append(VIS_EXPLORED | VIS_NOW | (VIS_CLOSE if d2 <= close * close + close else 0))
			var steps := maxi(absi(dx), absi(dy))
			out.append(maxi(steps - 1, 0))
			for k in range(1, steps):
				out.append(signi(dx) * ((2 * absi(dx) * k + steps) / (2 * steps)))
				out.append(signi(dy) * ((2 * absi(dy) * k + steps) / (2 * steps)))
	_vis_cache[r] = out
	return out


## The cells seen from a cell with a sight radius, with line of sight.
func _see_from(x: int, y: int, r: int, tall: bool = false, team: int = -1) -> PackedInt32Array:
	var rays := _vis_rays(r)
	var cost := los_high if height[y * w + x] > 0 else los_low
	if team >= 0 and team < _los_low_t.size():
		cost = _los_high_t[team] if height[y * w + x] > 0 else _los_low_t[team]
	if tall:
		cost = _los_none
	var out: PackedInt32Array = []
	var k := 0
	var n := rays.size()
	var budget := Tables.LOS_BUDGET
	while k < n:
		var tx := x + rays[k]
		var ty := y + rays[k + 1]
		var bits := rays[k + 2]
		var mids := rays[k + 3]
		k += 4
		var end := k + mids * 2
		if tx >= 0 and ty >= 0 and tx < w and ty < h:
			var spent := 0
			while k < end:
				spent += cost[(y + rays[k + 1]) * w + x + rays[k]]
				if spent >= budget:
					break
				k += 2
			if spent < budget:
				out.append(ty * w + tx)
				out.append(bits)
		k = end
	return out


## A finished wall hides what is behind it from every other team, the way a
## wood does but completely: the wall itself is seen, nothing past it. From
## high ground you look over a wall on low ground, and a watchtower looks
## over all of them. Worked out again only when a wall goes up or comes down.
func _refresh_wall_sight() -> void:
	var sig := 0
	for b in b_top:
		if b_hp[b] > 0 and b_type[b] == Tables.B_WALL and b_done[b] != 0:
			sig = (sig * 1000003 + (b_y[b] * w + b_x[b]) * 8 + b_side[b] + 1) & 0x3FFFFFFFFFFF
	if sig == _wall_sig and _los_low_t.size() == n_teams:
		return
	_wall_sig = sig
	var now: Dictionary = {}
	for b in b_top:
		if b_hp[b] > 0 and b_type[b] == Tables.B_WALL and b_done[b] != 0:
			now[b_y[b] * w + b_x[b]] = s_team[b_side[b]]
	# A diagonal run joins at corners, and a line of sight stepping corner to
	# corner would slip between two of its sections. The two cells pinched
	# between them stop sight too (they are themselves still seen).
	var pinch: Dictionary = {}
	for c: int in now:
		var x := c % w
		var y := c / w
		for dy: int in [-1, 1]:
			var nx := x + 1
			var ny := y + dy
			if nx >= w or ny < 0 or ny >= h:
				continue
			var d := ny * w + nx
			if now.get(d, -1) != now[c] or now.has(y * w + nx) or now.has(ny * w + x):
				continue
			pinch[y * w + nx] = now[c]
			pinch[ny * w + x] = now[c]
	for c: int in pinch:
		if not now.has(c):
			now[c] = pinch[c]
	if _los_low_t.size() != n_teams:
		_los_low_t.clear()
		_los_high_t.clear()
		for t in n_teams:
			_los_low_t.append(los_low.duplicate())
			_los_high_t.append(los_high.duplicate())
	# Only the cells that changed are written, and only views that can reach
	# one of them are worked out again.
	var changed: Array[int] = []
	for c: int in _wall_cells:
		if not now.has(c) or now[c] != _wall_cells[c]:
			changed.append(c)
	for c: int in now:
		if not _wall_cells.has(c) or _wall_cells[c] != now[c]:
			changed.append(c)
	_wall_cells = now
	if changed.is_empty():
		return
	for t in n_teams:
		var lo := _los_low_t[t]
		var hi := _los_high_t[t]
		for c in changed:
			var blocked: bool = now.has(c) and int(now[c]) != t
			lo[c] = Tables.LOS_BUDGET if blocked else los_low[c]
			hi[c] = (Tables.LOS_BUDGET if blocked and height[c] > 0 else los_high[c])
		_los_low_t[t] = lo
		_los_high_t[t] = hi
	for i in u_top:
		if u_hp[i] > 0 and _near_any(u_x[i], u_y[i], unit_sight(i), changed):
			_u_seen_key[i] = -1
	for b in b_top:
		if b_hp[b] > 0 and _near_any(b_x[b], b_y[b], bc_sight[b_type[b]] + bc_size[b_type[b]], changed):
			_b_seen_key[b] = -1


func _near_any(x: int, y: int, r: int, cells: Array[int]) -> bool:
	for c in cells:
		if absi(c % w - x) <= r and absi(c / w - y) <= r:
			return true
	return false


func _update_vision() -> void:
	_vision_ready = true
	_refresh_wall_sight()
	var n := w * h
	for t in n_teams:
		var g := vis[t]
		for c in n:
			if g[c] > 1:
				g[c] = 1
		vis[t] = g
	# A unit's view is worked out again only when it changes cell.
	for i in u_top:
		if u_hp[i] > 0:
			var sight := unit_sight(i)
			var key := ((u_y[i] * w + u_x[i]) * 64 + sight) * 4096 + (u_gen[i] & 4095)
			if _u_seen_key[i] != key:
				_u_seen_key[i] = key
				_u_seen[i] = _see_from(u_x[i], u_y[i], sight, false, s_team[u_side[i]])
			_stamp(s_team[u_side[i]], _u_seen[i])
	for b in b_top:
		if b_hp[b] > 0:
			var size := bc_size[b_type[b]]
			var sight := bc_sight[b_type[b]] if b_done[b] != 0 else mini(2, bc_sight[b_type[b]])
			if b_type[b] == Tables.B_TOWER and b_powered[b] == 0:
				sight = mini(2, sight)
			var key := (sight + 1) * 4096 + (b_gen[b] & 4095)
			if _b_seen_key[b] != key:
				_b_seen_key[b] = key
				_b_seen[b] = _see_from(b_x[b] + size / 2, b_y[b] + size / 2, sight, b_done[b] != 0 and Tables.BUILDINGS[b_type[b]].get("tall", false), s_team[b_side[b]])
			_stamp(s_team[b_side[b]], _b_seen[b])
	# Fog the mission lifts for a while (a drone pass, a radio report).
	var k := reveals.size() - 1
	while k >= 0:
		var rv: Array = reveals[k]
		if tick >= int(rv[4]):
			reveals.remove_at(k)
		else:
			_stamp(int(rv[0]), _see_from(int(rv[1]), int(rv[2]), int(rv[3]), true, int(rv[0])))
		k -= 1


func _stamp(team: int, seen: PackedInt32Array) -> void:
	var g := vis[team]
	var k := 0
	var n := seen.size()
	while k < n:
		g[seen[k]] |= seen[k + 1]
		k += 2
	vis[team] = g


# --- Rules the UI and the opponents ask about --------------------------------

func has_building(side: int, type: int) -> bool:
	for b in b_top:
		if b_hp[b] > 0 and b_side[b] == side and b_type[b] == type and b_done[b] != 0:
			return true
	return false


func count_buildings(side: int, type: int, include_unfinished: bool) -> int:
	var n := 0
	for b in b_top:
		if b_hp[b] > 0 and b_side[b] == side and b_type[b] == type and (include_unfinished or b_done[b] != 0):
			n += 1
	return n


func building_unlocked(side: int, type: int) -> bool:
	if not Tables.BUILDINGS[type]["buildable"] or s_allow_bld[side][type] == 0:
		return false
	var needs := bc_needs[type]
	return needs < 0 or has_building(side, needs)


# --- Prices -------------------------------------------------------------------

## The surcharge a unit class carries for each hardware upgrade it has.
func surcharge(cls: int) -> int:
	return maxi(1, uc_cost[cls] * Tables.UPGRADE_SURCHARGE_PCT / 100)


## Whether a research item re-equips this unit class.
func upgrades(r: int, cls: int) -> bool:
	match String(Tables.RESEARCH[r].get("scales", "")):
		"inf": return uc_kind[cls] == Tables.KIND_INF
		"veh": return uc_kind[cls] == Tables.KIND_VEH
		"arty": return cls == Tables.U_ARTY
	return false


## What a unit costs this side now: its price plus a surcharge for every
## hardware upgrade the side has for it.
func price_unit(side: int, cls: int) -> int:
	var p := uc_cost[cls]
	for r in Tables.RESEARCH.size():
		if s_research[side][r] == 2 and upgrades(r, cls):
			p += surcharge(cls)
	return p


## What a building costs this side now (an upgraded wall costs more).
func price_building(side: int, type: int) -> int:
	var p := bc_cost[type]
	if type == Tables.B_WALL:
		var r := Tables.res("walls")
		if r >= 0 and s_research[side][r] == 2:
			p += Tables.WALL_SURCHARGE
	return p


## What a research item costs this side now. A standard upgrade costs its
## list price. A hardware upgrade costs SCALED_DISCOUNT less, plus half the
## surcharge for everything of the side's it re-equips.
func research_cost(side: int, r: int) -> int:
	var base := int(Tables.RESEARCH[r]["cost"])
	var scales := String(Tables.RESEARCH[r].get("scales", ""))
	if scales == "":
		return base
	var total := maxi(50, base - Tables.SCALED_DISCOUNT)
	if scales == "wall":
		total += building_count(side, Tables.B_WALL) * Tables.WALL_SURCHARGE / 2
		return total
	var half := 0
	for i in u_top:
		if u_hp[i] > 0 and u_side[i] == side and upgrades(r, u_cls[i]):
			half += surcharge(u_cls[i])
	return total + half / 2


## How many of the side's things a research item would re-equip now.
func upgrade_reach(side: int, r: int) -> int:
	var scales := String(Tables.RESEARCH[r].get("scales", ""))
	if scales == "wall":
		return building_count(side, Tables.B_WALL)
	var n := 0
	if scales != "":
		for i in u_top:
			if u_hp[i] > 0 and u_side[i] == side and upgrades(r, u_cls[i]):
				n += 1
	return n


## Command centres: the High Command and every finished Command Post.
func centres(side: int) -> int:
	var n := 0
	for b in b_top:
		if b_hp[b] > 0 and b_side[b] == side and (b_type[b] == Tables.B_HQ or (b_type[b] == Tables.B_POST and b_done[b] != 0)):
			n += 1
	return n


## How many of a building the side may have, or -1 for no limit: the
## full quota for its High Command and half as much again for each finished
## Command Post, rounded down (barracks 4, then +2 a post; factories 2,
## then +1). Command Posts are themselves limited this way: one post's half
## of one rounds down, so a side holds one post besides its High Command.
## That caps how far a base can creep across the map without a direct rule.
func building_cap(side: int, type: int) -> int:
	var per := int(Tables.BUILDINGS[type].get("per_centre", 0))
	if per <= 0:
		return -1
	var hqs := 0
	var posts := 0
	for b in b_top:
		if b_hp[b] <= 0 or b_side[b] != side:
			continue
		if b_type[b] == Tables.B_HQ:
			hqs += 1
		elif b_type[b] == Tables.B_POST and b_done[b] != 0:
			posts += 1
	return (per * 2 * maxi(1, hqs) + per * posts) / 2


## How many of a building the side has, finished or not, leaving out one
## (a building being moved).
func building_count(side: int, type: int, ignore: int = -1) -> int:
	var n := 0
	for b in b_top:
		if b != ignore and b_hp[b] > 0 and b_side[b] == side and b_type[b] == type:
			n += 1
	return n


## Whether the side is under its limit for a building.
func under_cap(side: int, type: int, ignore: int = -1) -> bool:
	var cap := building_cap(side, type)
	return cap < 0 or building_count(side, type, ignore) < cap


## Whether this battle offers the building at all (a campaign level may
## not). Different from building_unlocked, which also asks for its
## prerequisite to stand.
func building_allowed(side: int, type: int) -> bool:
	return bool(Tables.BUILDINGS[type]["buildable"]) and s_allow_bld[side][type] != 0


func unit_allowed(side: int, cls: int) -> bool:
	return s_allow_unit[side][cls] != 0


func research_allowed(side: int, r: int) -> bool:
	return s_allow_res[side][r] != 0


## Marks a research item done and applies what it does, at once.
func grant_research(side: int, r: int) -> void:
	if s_research[side][r] == 2:
		return
	_apply_research(side, r)


func _apply_research(side: int, r: int) -> void:
	s_research[side][r] = 2
	var fx: Dictionary = Tables.RESEARCH[r]["fx"]
	for key: int in fx:
		s_mods[side][key] += int(fx[key])
	_power_dirty = true


## Lifts the fog round a point for a team until a tick (a drone pass, a
## radio report).
func reveal(team: int, x: int, y: int, radius: int, ticks: int) -> void:
	reveals.append([team, x, y, radius, tick + ticks])
	_update_vision()


## Ends the battle now with a winner (the mission script decides some).
func finish(team: int) -> void:
	if winner_team >= 0 or winner_team == -2:
		return
	winner_team = team
	events.append([EV_OVER, winner_team])


func cell_buildable(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= w or y >= h:
		return false
	var c := y * w + x
	return tr_build[terrain[c]] != 0 and occ_bld[c] == 0 and not cell_has_unit(c) and not wreck_at(x, y)


## Building is allowed near the High Command and near every Command Post.
## A Command Post itself may go further out, so posts can leapfrog.
func in_build_radius(side: int, type: int, x: int, y: int, ignore: int = -1) -> bool:
	var size := bc_size[type]
	for b in b_top:
		if b_hp[b] <= 0 or b_side[b] != side or b_done[b] == 0 or b == ignore:
			continue
		var radius := 0
		if b_type[b] == Tables.B_HQ:
			radius = Tables.BUILD_RADIUS
		elif b_type[b] == Tables.B_POST:
			radius = Tables.POST_BUILD_RADIUS
		else:
			continue
		if type == Tables.B_POST:
			radius = Tables.POST_REACH
		radius += s_mods[side][Tables.M_BUILD_RADIUS]
		var bs := bc_size[b_type[b]]
		var gap_x := maxi(maxi(b_x[b] - (x + size - 1), x - (b_x[b] + bs - 1)), 0)
		var gap_y := maxi(maxi(b_y[b] - (y + size - 1), y - (b_y[b] + bs - 1)), 0)
		if maxi(gap_x, gap_y) <= radius:
			return true
	return false


## True when nothing is built within one cell of the footprint, so units
## can always walk between buildings.
func lane_clear(x: int, y: int, size: int) -> bool:
	for yy in range(y - 1, y + size + 1):
		for xx in range(x - 1, x + size + 1):
			if xx < 0 or yy < 0 or xx >= w or yy >= h:
				return false
			if occ_bld[yy * w + xx] != 0:
				return false
	return true


## Whether a cell can take part of a new building of this side: open,
## buildable ground with no unit or wreck on it. The side's own walls count
## as open for anything but another wall (they are replaced, see
## walls_under), and so do the cells of `ignore` (a building being moved).
func cell_free_for(side: int, type: int, x: int, y: int, ignore: int = -1) -> bool:
	if x < 0 or y < 0 or x >= w or y >= h:
		return false
	var c := y * w + x
	if tr_build[terrain[c]] == 0 or cell_has_unit(c) or wreck_at(x, y):
		return false
	var ob := occ_bld[c]
	if ob == 0 or ob - 1 == ignore:
		return true
	return type != Tables.B_WALL and b_type[ob - 1] == Tables.B_WALL and b_side[ob - 1] == side


## The side's own walls under a footprint: they go when the building goes up.
func walls_under(side: int, type: int, x: int, y: int) -> PackedInt32Array:
	var out: PackedInt32Array = []
	if type == Tables.B_WALL:
		return out
	var size := bc_size[type]
	for yy in range(maxi(0, y), mini(h, y + size)):
		for xx in range(maxi(0, x), mini(w, x + size)):
			var ob := occ_bld[yy * w + xx]
			if ob != 0 and b_type[ob - 1] == Tables.B_WALL and b_side[ob - 1] == side and not out.has(ob - 1):
				out.append(ob - 1)
	return out


func wall_refund(side: int, type: int, x: int, y: int) -> int:
	return walls_under(side, type, x, y).size() * (price_building(side, Tables.B_WALL) * Tables.WALL_UNDER_REFUND_PCT / 100)


## Puts up a building that has been paid for: replaces the side's walls
## under it (paying part of them back), clears any ruin it covers, and
## starts it head_pct of the way along.
func _build_at(side: int, type: int, x: int, y: int, head_pct: int) -> int:
	for wb in walls_under(side, type, x, y):
		s_money[side] += price_building(side, Tables.B_WALL) * Tables.WALL_UNDER_REFUND_PCT / 100
		_kill_building(wb, -1, true)
	var size := bc_size[type]
	var k := ruins.size() - 1
	while k >= 0:
		var r := ruins[k]
		var rs := bc_size[int(r["type"])]
		if int(r["x"]) < x + size and x < int(r["x"]) + rs and int(r["y"]) < y + size and y < int(r["y"]) + rs:
			ruins.remove_at(k)
		k -= 1
	var b := add_building(side, type, x, y, false)
	if b < 0:
		return -1
	if head_pct > 0:
		var total := bc_time[type]
		b_prog[b] = total * head_pct / 100
		b_hp[b] += bc_hp[type] * 9 / 10 * b_prog[b] / total
	events.append([EV_PLACED, b, type, side])
	return b


## Buildings that may be moved: everything but the High Command and walls.
func movable(b: int) -> bool:
	return b_type[b] != Tables.B_HQ and b_type[b] != Tables.B_WALL


func move_cost(b: int) -> int:
	return bc_cost[b_type[b]] * Tables.MOVE_PCT / 100


## Empty when building b may be moved to (x, y), otherwise why not.
func relocate_error(side: int, b: int, x: int, y: int) -> String:
	if not _my_bld(side, b) or not movable(b):
		return "That cannot be moved"
	if b_done[b] == 0:
		return "Finish building it first"
	if x == b_x[b] and y == b_y[b]:
		return "Pick a new site"
	return place_error(side, b_type[b], x, y, move_cost(b), b, false)


## Moves a building: pays, puts it up part-built at the new site and takes
## the old one down. Its queue goes with it; the item under way is paid back
## and will be paid again when the work restarts.
func _relocate(side: int, b: int, x: int, y: int) -> void:
	var type := b_type[b]
	s_money[side] -= move_cost(b)
	var q := b_queue[b].duplicate()
	if b_paid[b] != 0 and not q.is_empty():
		var item := q[0]
		s_money[side] += b_paid_amt[b]
		if item < 100:
			s_units[side] -= 1
		b_paid[b] = 0
		b_work[b] = 0
	_kill_building(b, -1, true)
	var nb := _build_at(side, type, x, y, Tables.MOVE_HEAD_PCT)
	if nb < 0:
		return
	b_queue[nb] = q
	for item in q:
		if item >= 100:
			s_research[side][item - 100] = 1


func ruin_index(id: int) -> int:
	for k in ruins.size():
		if int(ruins[k]["id"]) == id:
			return k
	return -1


## The side's ruin covering a cell: its id, or -1.
func ruin_at(side: int, x: int, y: int) -> int:
	for r in ruins:
		var rs := bc_size[int(r["type"])]
		if int(r["side"]) == side and x >= int(r["x"]) and x < int(r["x"]) + rs and y >= int(r["y"]) and y < int(r["y"]) + rs:
			return int(r["id"])
	return -1


func restore_cost(k: int) -> int:
	return bc_cost[int(ruins[k]["type"])] * Tables.RESTORE_PCT / 100


func restore_error(side: int, k: int) -> String:
	if k < 0 or k >= ruins.size() or int(ruins[k]["side"]) != side:
		return "Nothing to rebuild"
	var r := ruins[k]
	return place_error(side, int(r["type"]), int(r["x"]), int(r["y"]), restore_cost(k), -1, false)


## Empty when the building may be placed, otherwise the reason in words.
## price overrides the cost (-1: the full price); ignore is a building whose
## cells count as free (one being moved); unlock false skips the check that
## the building type is available (a ruin or a move).
func place_error(side: int, type: int, x: int, y: int, price: int = -1, ignore: int = -1, unlock: bool = true) -> String:
	if not Tables.BUILDINGS[type]["buildable"]:
		return "Cannot be built"
	if unlock and s_allow_bld[side][type] == 0:
		return "Not available in this operation"
	if unlock and not building_unlocked(side, type):
		return "Needs a %s first" % Tables.BUILDINGS[bc_needs[type]]["name"]
	if not under_cap(side, type, ignore):
		if type == Tables.B_POST:
			return "Limit reached: one Command Post"
		return "Limit reached: %d. Each Command Post adds half as many again" % building_cap(side, type)
	var size := bc_size[type]
	if x < 0 or y < 0 or x + size > w or y + size > h:
		return "Off the map"
	var h0 := height[y * w + x]
	for yy in range(y, y + size):
		for xx in range(x, x + size):
			if not cell_free_for(side, type, xx, yy, ignore):
				return "Ground is blocked"
			if height[yy * w + xx] != h0:
				return "Ground is not level"
	if not in_build_radius(side, type, x, y, ignore):
		return "Too far from your High Command or a Command Post"
	var seen := sight_error(side, x, y, size)
	if seen != "":
		return seen
	var cost := price_building(side, type) if price < 0 else price
	if s_money[side] + wall_refund(side, type, x, y) < cost:
		return "Not enough money"
	return ""


func unit_unlocked(side: int, cls: int) -> bool:
	if s_allow_unit[side][cls] == 0:
		return false
	var r := Tables.unlock_of(cls)
	if r >= 0 and s_research[side][r] != 2:
		return false
	return uc_needs[cls] < 0 or has_building(side, uc_needs[cls])


func train_error(side: int, b: int, cls: int) -> String:
	if not _my_bld(side, b) or b_done[b] == 0 or b_type[b] != uc_at[cls]:
		return "Cannot train that here"
	if s_allow_unit[side][cls] == 0:
		return "Not available in this operation"
	var unlock := Tables.unlock_of(cls)
	if unlock >= 0 and s_research[side][unlock] != 2:
		return "Research %s first" % Tables.RESEARCH[unlock]["name"]
	if not unit_unlocked(side, cls):
		return "Needs a %s first" % Tables.BUILDINGS[uc_needs[cls]]["name"]
	if b_queue[b].size() >= Tables.QUEUE_CAP:
		return "Queue is full"
	return ""


func research_error(side: int, b: int, r: int) -> String:
	if not _my_bld(side, b) or b_done[b] == 0 or b_type[b] != Tables.B_LAB:
		return "Needs a Research Lab"
	if s_allow_res[side][r] == 0:
		return "Not available in this operation"
	if s_research[side][r] != 0:
		return "Already researched"
	var needs: int = Tables.RESEARCH[r]["needs"]
	if needs >= 0 and s_research[side][needs] != 2:
		return "Needs %s first" % Tables.RESEARCH[needs]["name"]
	# A lab works on one project at a time. It has no queue.
	if not b_queue[b].is_empty():
		return "The lab is busy: one project at a time"
	return ""


func _check_victory() -> void:
	var teams_alive := {}
	for s in n_sides:
		s_alive[s] = 1 if s_life[s] == LIFE_SCRIPT else 0
	for b in b_top:
		if b_hp[b] > 0:
			var bs := b_side[b]
			if b_type[b] == Tables.B_HQ or (s_life[bs] == LIFE_ANY and b_type[b] != Tables.B_WALL):
				s_alive[bs] = 1
	for i in u_top:
		if u_hp[i] > 0 and s_life[u_side[i]] == LIFE_ANY:
			s_alive[u_side[i]] = 1
	for s in n_sides:
		if s_alive[s] != 0:
			teams_alive[s_team[s]] = true
	if teams_alive.size() <= 1:
		winner_team = teams_alive.keys()[0] if teams_alive.size() == 1 else -2
		events.append([EV_OVER, winner_team])


## One number that changes if any rule-relevant state differs.
func state_hash() -> int:
	var parts: Array = [tick, _rng, s_money, s_units, u_hp.slice(0, u_top), u_x.slice(0, u_top), u_y.slice(0, u_top),
		u_cls.slice(0, u_top), u_order.slice(0, u_top), b_hp.slice(0, b_top), b_type.slice(0, b_top), b_prog.slice(0, b_top), p_t]
	return hash(parts)
