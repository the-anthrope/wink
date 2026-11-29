class_name MusicDirector
extends Node
## Reads the battle and sets how tense the score is.
##
## The score (rendered by tools/music_render.py) is five tempo-locked stems
## that loop together; Sfx plays them in sync. This decides, many times a
## second, how loud each one should be, from one number, the intensity
## (0 calm .. 1 climax), and brings layers in on bar lines so it never
## sounds like tracks switching:
##   bed    dark pad and drone       always, under everything
##   pulse  clock, heartbeat, bass   from 0.15: something is coming
##   drive  war drums, low strings   from 0.40: the fight
##   high   high strings, brass      from 0.80: the climax (ordinary fighting
##                                   tops out at 0.78; only real danger, a
##                                   base overrun or a headquarters under
##                                   fire, goes past it)
##   rise   endless rising tone      in a countdown's last minute, and while
##                                   a headquarters is under fire
##   clock  the clock at double time a countdown's last half minute
##
## A countdown asks for its layers directly, whatever the fighting: the
## clock at full in its last minute, the drums in its last half minute (and
## the double-time clock), the high strings in its last twelve seconds.
##
## Intensity comes from the game, smoothed with a quick attack and a slow
## release: fighting near the camera and near the player's buildings
## (shots, impacts, deaths, weighted by distance), enemies seen near the
## base, the player's losses, under-attack alerts, the countdown, scripted
## waves, the enemy headquarters taking fire, and a slow rise as a match
## goes on. After a big fight it lets the music breathe, so the next
## build-up lands. Stingers mark waves, attacks, objectives and the end.
##
## Feed it with on_event() for every world event and set focus to the
## camera's point; it reads the world itself every second. Tools can drive
## it without a world through the push_* functions.

const BED := 0
const PULSE := 1
const DRIVE := 2
const HIGH := 3
const RISE := 4
const CLOCK := 5
const LAYERS := 6
## Per layer: intensity at which it comes in, below which it leaves,
## seconds to fade in, seconds to fade out, its level (dB) at entry, and
## the intensity at which it reaches full level.
const ENTER: Array[float] = [0.0, 0.15, 0.40, 0.80, 2.0, 2.0]
const LEAVE: Array[float] = [-1.0, 0.10, 0.33, 0.65, 2.0, 2.0]
## Seconds a layer's reason to leave must hold before it goes (no flapping).
## HIGH has none: its five seconds of eligibility already are its hold, and
## it then leaves on the next bar (round-5 review: silent 7-9 s after the
## exceptional moment, not 10-14).
const CONFIRM: Array[float] = [0.0, 3.0, 2.5, 0.0, 1.0, 1.0]
## Seconds to fade in: the first part (up to the entry level) is quick, so a
## layer arrives with its attack on the line, and only the build is slow.
const FADE_IN: Array[float] = [3.0, 1.0, 0.04, 1.5, 2.0, 0.5]
const FADE_OUT: Array[float] = [4.0, 4.0, 2.5, 3.0, 3.0, 2.0]
const ENTRY_DB: Array[float] = [-1.5, -9.0, -6.0, -5.0, -14.0, -10.0]
const FULL_AT: Array[float] = [0.35, 0.5, 0.72, 0.97, 1.0, 1.0]
## Where each layer may come in or go: on a beat (the clock), a bar, or
## every second bar (the high strings re-bow every two bars), and how long
## before that line the fade starts (the drums are up for their downbeat).
const LINE: Array[float] = [2.0, 0.5, 2.0, 4.0, 2.0, 0.5]
## Long enough for the 50 ms entry ramp and a frame, so the attack is whole.
## 120 ms: at 30 frames a second the 50 ms ramp, a frame to notice the line
## and a frame of slack (round-4 and round-5 reviews).
const PRE: Array[float] = [0.0, 0.12, 0.12, 0.12, 0.0, 0.12]
## A line is only taken if this much more than its pre-roll is left before
## it (a frame and the mixer's update); otherwise the following line.
const LEAD_MARGIN := 0.045
## Ordinary fighting, however hot, stays under the climax.
const COMBAT_TOP := 0.78

## Heat each shot adds, by weapon (Tables.W_*), before distance.
const FIRE_HEAT: Array[float] = [0.05, 0.3, 0.12, 0.07, 0.14, 0.45, 0.5, 0.08, 0.45]
const ATTACK := 1.2        ## Seconds for intensity to rise most of the way.
const RELEASE := 6.0       ## Seconds for it to fall most of the way...
const HOLD := 2.5          ## ...once the fighting has been quieter for this long.
const SAFE_RELEASE := 3.5  ## Faster still once an objective is won and all is quiet.
const CALM_RELEASE := 4.0  ## And once the fighting has really stopped for a few seconds.
const HEAT_TAU := 2.8      ## How long a burst of fighting keeps counting.
const LOSS_TAU := 12.0
const NEAR := 14.0         ## World units from the camera at which a sound counts half.

var sfx: Sfx
var world: World
var view: BattleView
var side: int = 0
var focus := Vector3.ZERO
var intensity: float = 0.0  ## Smoothed, what the music plays.
var target: float = 0.0     ## Unsmoothed, what the battle asks for.
## Optional: [time, intensity, target, layer gains...] every 0.25 s, for tools.
var log_curve: bool = false
var curve: Array = []
var marks: Array = []       ## [time, label] for each stinger and key moment, for tools.

var _t: float = 0.0
var _wall: float = 0.0   ## Real time, pauses included (for logs: it matches a recording).
var _heat: float = 0.0
var _losses: float = 0.0
var _threat: float = 0.0
var _alert_until: float = -100.0
var _wave_until: float = -100.0
var _climax_until: float = -100.0
var _breather_until: float = -100.0
var _hold_until: float = 0.0
var _fighting: float = 0.0           ## The part of the target that is fighting, threat and losses.
var _peak: float = 0.0
var _on: Array[bool] = [true, false, false, false, false, false]
var _gain: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _due: PackedFloat32Array = [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0]   ## Bar time a pending change waits for.
var _off_since: PackedFloat32Array = [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0]  ## When a layer's reason to leave began.
var _calm_since: float = -1.0         ## When the fighting last dropped away.
var _special_until: float = -100.0    ## The high layer may stay while a climax, an overrun or a final countdown is recent.
var _danger: float = 0.0
var _epoch: int = -1                  ## Sfx.score_epoch seen last: the score restarted, pending lines are stale.
var _hq_dmg: Dictionary = {}          ## HQ building -> recent damage, share of its full strength.
var _hq_engaged: Dictionary = {}      ## Enemy HQ -> the player's units are near it.
var _scan_t: float = 0.0
var _log_t: float = 0.0
var _timer_left: float = -1.0
var _timer_total: float = 0.0
var _timer_mark: int = -1
var _waves_seen: Array = []
var _objectives_done: int = 0
var _last_sting: Dictionary = {}
var _base: PackedFloat32Array = []   ## Coarse grid: how close each 4x4 block is to the player's buildings.
var _bw: int = 0
var _bh: int = 0
var _started: bool = false
var _safe_until: float = -100.0  ## An objective was just won: let go quickly.
## The battle is paused: the music holds where it is, a little quieter.
var paused: bool = false
var _was_paused: bool = false
var _print_log: bool = OS.get_cmdline_user_args().has("--musiclog")
var _print_t: float = 0.0


func setup(fx: Sfx, wd: World, bv: BattleView, player_side: int) -> void:
	sfx = fx
	world = wd
	view = bv
	side = player_side
	if world != null and world.mission != null:
		_waves_seen = world.mission.waves.duplicate()
		_objectives_done = _count_done()


func _ready() -> void:
	if sfx != null:
		sfx.score_begin(self)
		_started = true


func _exit_tree() -> void:
	if sfx != null and _started:
		sfx.score_end(self)


# --- What the battle tells it -------------------------------------------------

func on_event(ev: Array) -> void:
	if world == null:
		return
	match int(ev[0]):
		World.EV_FIRE:
			var wid: int = ev[2]
			var w: float = FIRE_HEAT[wid] if wid < FIRE_HEAT.size() else 0.1
			_heat += w * maxf(_near(ev[3], ev[4]), _near(ev[5], ev[6]))
		World.EV_IMPACT:
			var proj := world.wp_proj[int(ev[1])]
			if proj == Tables.P_ROCKET:
				_heat += 0.4 * _near(ev[2], ev[3])
			elif proj == Tables.P_SHELL or proj == Tables.P_MISSILE:
				_heat += 0.25 * _near(ev[2], ev[3])
		World.EV_UNIT_DIED:
			var veh := world.uc_kind[int(ev[2])] == Tables.KIND_VEH
			_heat += (1.6 if veh else 0.5) * _near(ev[4], ev[5])
			if int(ev[3]) == side:
				_losses += 0.35 if veh else 0.1
		World.EV_BLD_DIED:
			if ev.size() > 6 and bool(ev[6]):
				return
			_heat += 2.5 * _near(ev[4], ev[5])
			if int(ev[3]) == side:
				_losses += 1.0 if int(ev[2]) == Tables.B_HQ else 0.45
		World.EV_ALERT:
			if int(ev[1]) == side:
				push_alert()
		World.EV_HIT:
			var ref: int = ev[1]
			if ref >= World.BLD_REF:
				var b := ref - World.BLD_REF
				if world.b_type[b] == Tables.B_HQ and world.b_hp[b] > 0:
					# A headquarters under fire is the climax: the player's
					# own, or an enemy one the player's troops are attacking
					# in sight of the camera (not someone else's fight). It
					# counts damage, a share of the building's strength, so
					# a stray rifle round does not do it.
					# The hit says what it did and who did it: the first blow
					# counts in full, and only the player's own blows count
					# against an enemy headquarters (someone else's attack
					# beside the player's troops is not their climax).
					var drop := int(ev[4]) if ev.size() > 4 else 0
					var by := int(ev[3]) if ev.size() > 3 else -1
					var mine := world.b_side[b] == side
					if not mine and (by < 0 or world.s_team[by] != world.s_team[side]):
						drop = 0
					var full := maxf(1.0, float(world.bc_hp[world.b_type[b]]))
					_hq_dmg[b] = float(_hq_dmg.get(b, 0.0)) + float(drop) / full
					var dx := float(world.b_x[b]) + 1.0 - focus.x
					var dz := float(world.b_y[b]) + 1.0 - focus.z
					var seen := view == null or view.cell_visible(world.b_x[b], world.b_y[b])
					var ours := bool(_hq_engaged.get(b, false)) and seen and dx * dx + dz * dz < 28.0 * 28.0
					if (mine or ours) and float(_hq_dmg[b]) >= 0.06:
						push_climax(5.0)


## A burst of fighting of the given weight, already weighted by distance.
func push_heat(w: float) -> void:
	_heat += w


func push_loss(w: float) -> void:
	_losses += w


func push_threat(v: float) -> void:
	_threat = clampf(v, 0.0, 1.0)


func push_alert() -> void:
	var fresh := _t > _alert_until
	_alert_until = _t + 12.0
	# The stinger only when it tells the player something: not in the
	# middle of a fight they are already watching.
	if fresh and intensity < 0.55:
		_sting("attack", 45.0)


func push_wave() -> void:
	_wave_until = _t + 28.0
	_sting("wave", 20.0)


func push_climax(secs: float) -> void:
	_climax_until = maxf(_climax_until, _t + secs)


## The base is overrun (tools: 0..1, as the world scan would find it).
func push_danger(v: float) -> void:
	_danger = clampf(v, 0.0, 1.0)


## The mission's countdown: seconds left and its full length (left <= 0:
## no countdown any more).
func push_timer(left: float, total: float) -> void:
	if left <= 0.0:
		_timer_left = -1.0
		return
	_timer_left = left
	_timer_total = maxf(total, left)


## An objective is won: the cue, and if the fighting has died down, a quick
## release into calm.
func push_objective() -> void:
	_sting("objective", 8.0)
	_safe_until = _t + 20.0


## The battle is over: the score gives way to the victory or defeat cue.
func finish(won: bool) -> void:
	_mark("victory" if won else "defeat")
	if sfx != null:
		sfx.score_finale(won)


# --- Every frame -----------------------------------------------------------------

func _process(dt: float) -> void:
	_wall += dt
	if paused:
		# Everything holds still; the music steps back while the menu is up,
		# warnings waiting to play are dropped, and the lines are worked out
		# afresh on the way back.
		if sfx != null:
			sfx.duck_music(5.0, 0.15, "pause")
			if not _was_paused:
				sfx.cancel_stingers()
		_was_paused = true
		_due.fill(-1.0)
		return
	_was_paused = false
	_t += dt
	_heat *= exp(-dt / HEAT_TAU)
	_losses *= exp(-dt / LOSS_TAU)
	for b: int in _hq_dmg.keys():
		_hq_dmg[b] = float(_hq_dmg[b]) * exp(-dt / 4.0)
	if world != null:
		_scan_t -= dt
		if _scan_t <= 0.0:
			_scan_t = 1.0
			_scan()
	_steer(dt)
	_apply(dt)
	if _print_log:
		_print_t -= dt
		if _print_t <= 0.0:
			_print_t = 2.0
			print("MUSIC t %5.0f  intensity %.2f  target %.2f  heat %.1f  threat %.2f  danger %.2f  losses %.2f  layers %s" % [
				_t, intensity, target, _heat, _threat, _danger, _losses, str(Array(_gain).map(func(g: float) -> String: return "%.2f" % g))])
	if log_curve:
		_log_t -= dt
		if _log_t <= 0.0:
			_log_t = 0.25
			var row: Array = [snappedf(_wall, 0.01), snappedf(intensity, 0.001), snappedf(target, 0.001)]
			for i in LAYERS:
				row.append(snappedf(_gain[i], 0.001))
			curve.append(row)


## What the battle asks for right now, before smoothing.
func _target() -> float:
	var combat := 1.0 - exp(-_heat / 10.0)
	var loss := clampf(_losses, 0.0, 1.0)
	# Several sources at once add up, but never past 1.
	var mix := 1.0 - (1.0 - combat) * (1.0 - 0.6 * _threat) * (1.0 - 0.35 * loss)
	_fighting = mix
	var fight := mix * COMBAT_TOP
	# Real danger goes past it, on purpose: the base overrun while a hot
	# fight is on brings the high strings in.
	if world != null:
		_danger = clampf((_threat - 0.45) / 0.35, 0.0, 1.0) * clampf((combat - 0.45) / 0.35, 0.0, 1.0)
	if _danger > 0.25:
		fight = maxf(fight, 0.82 + 0.08 * _danger)
	var floor_v := 0.0
	# A match builds: the bed darkens a little over twenty minutes (never
	# enough to bring the clock in by itself).
	floor_v = maxf(floor_v, minf(0.09, _t / 1200.0 * 0.09))
	if _t < _alert_until:
		floor_v = maxf(floor_v, 0.36)
	if _t < _wave_until:
		# A wave is coming: the clock and the heartbeat, up to the edge of
		# the drums, held until it arrives (the fighting brings the drums).
		floor_v = maxf(floor_v, 0.37 * clampf((_wave_until - _t) / 6.0, 0.0, 1.0))
	if _timer_left > 0.0 and _timer_total > 0.0:
		# The countdown: the clock creeps in as it runs (its last minute asks
		# for its layers directly, see _apply()).
		var prog := 1.0 - _timer_left / _timer_total
		floor_v = maxf(floor_v, 0.1 + 0.15 * pow(prog, 1.5))
	# After a big fight the floors give way for a while, so it breathes.
	if _t < _breather_until and (_timer_left < 0.0 or _timer_left > 45.0):
		floor_v *= 0.45
	var out := maxf(floor_v, fight)
	if _t < _climax_until:
		out = 1.0
	return clampf(out, 0.0, 1.0)


func _steer(dt: float) -> void:
	target = _target()
	var quiet := _fighting < 0.25 and _threat < 0.1
	if quiet:
		if _calm_since < 0.0:
			_calm_since = _t
	else:
		_calm_since = -1.0
	var safe := _t < _safe_until and quiet
	var calm := quiet and _t - _calm_since > 3.0
	if _t < _climax_until or _danger > 0.25 or (_timer_left > 0.0 and _timer_left <= 12.0):
		_special_until = _t + 5.0
	if target >= intensity:
		intensity += (target - intensity) * (1.0 - exp(-dt / ATTACK))
		if target > intensity - 0.05:
			_hold_until = _t + HOLD
	elif _t > _hold_until or safe or calm:
		var rel := RELEASE
		if safe:
			rel = SAFE_RELEASE
		elif calm:
			rel = CALM_RELEASE
		intensity += (target - intensity) * (1.0 - exp(-dt / rel))
	_peak = maxf(_peak, intensity)
	if _peak > 0.72 and _fighting < 0.25:
		# The fight is over: let the music breathe before the next one.
		_breather_until = _t + 30.0
		_peak = 0.0


## Decides which layers play and how loud, moving changes to bar lines.
func _apply(dt: float) -> void:
	if sfx == null:
		return
	var clock := sfx.score_clock()
	if sfx.score_epoch != _epoch:
		# The score started again from its first bar: pending lines are stale.
		_epoch = sfx.score_epoch
		_due.fill(-1.0)
	var left := _timer_left if _timer_left > 0.0 else 1000.0
	var rise_want := 0.0
	if _timer_left > 0.0 and _timer_left <= 60.0:
		# Absolute time: a long countdown does not spend minutes rising.
		rise_want = 0.15 + 0.4 * smoothstep(60.0, 30.0, _timer_left) + 0.45 * smoothstep(30.0, 12.0, _timer_left)
	if _t < _climax_until:
		rise_want = 1.0
	for i in LAYERS:
		var want_on: bool
		var floor_db := -100.0   # a countdown's own demand on this layer
		if i == RISE:
			want_on = rise_want > 0.05 if not _on[i] else rise_want > 0.02
		elif i == BED:
			want_on = true
		elif i == CLOCK:
			want_on = left <= 30.0
		else:
			want_on = intensity >= ENTER[i] if not _on[i] else intensity >= LEAVE[i]
			if i == HIGH:
				# The climax layer is for exceptional moments only: once they
				# are over it goes, however hot the ordinary fight.
				want_on = want_on and _t < _special_until
			if i == PULSE and left <= 60.0:
				floor_db = 0.0
			elif i == DRIVE and left <= 30.0:
				floor_db = -3.0
			elif i == HIGH and left <= 12.0:
				floor_db = -2.0
			want_on = want_on or floor_db > -100.0
		# Leaving waits until the reason has held a moment.
		if _on[i] and not want_on:
			if _off_since[i] < 0.0:
				_off_since[i] = _t
			if _t - _off_since[i] < CONFIRM[i]:
				want_on = true
		else:
			_off_since[i] = -1.0
		if want_on != _on[i]:
			if _due[i] < 0.0:
				# Wait for the layer's next line (a beat, a bar, two bars).
				# Leaving, the high strings go on the next bar rather than
				# waiting out their two-bar re-bow.
				var step := LINE[i] if want_on or i != HIGH else 2.0
				_due[i] = fposmod(_next_line(clock, step, PRE[i] + LEAD_MARGIN) - PRE[i], Sfx.SCORE_LOOP)
			elif _passed(clock, _due[i]):
				_on[i] = want_on
				_due[i] = -1.0
		else:
			_due[i] = -1.0
		var g := 0.0
		if _on[i]:
			var lvl := ENTRY_DB[i]
			if i == RISE:
				lvl = lerpf(-14.0, 0.0, rise_want)
			elif i == CLOCK:
				lvl = lerpf(ENTRY_DB[i], 0.0, smoothstep(30.0, 12.0, left))
			else:
				lvl = lerpf(ENTRY_DB[i], 0.0, clampf((intensity - maxf(ENTER[i], 0.0)) / maxf(FULL_AT[i] - maxf(ENTER[i], 0.0), 0.01), 0.0, 1.0))
			g = db_to_linear(maxf(lvl, floor_db))
		var rate := 1.0 / (FADE_IN[i] if g > _gain[i] else FADE_OUT[i])
		# Up to the entry level at once (50 ms), so the attack on the line is
		# heard; the build above it takes FADE_IN.
		var entry := db_to_linear(ENTRY_DB[i])
		if g > _gain[i] and _gain[i] < entry:
			rate = maxf(rate, entry / 0.05)
		_gain[i] = move_toward(_gain[i], g, rate * dt)
		sfx.score_layer(i, _gain[i])


func _next_line(clock: float, step: float, lead: float = 0.05) -> float:
	if clock < 0.0:
		return 0.0
	# Changes that would land too close to the line (less than lead before
	# it: the layer's pre-roll and a margin) wait for the next one.
	return fmod(ceilf((clock + maxf(lead, 0.05)) / step) * step, Sfx.SCORE_LOOP)


func _passed(clock: float, due: float) -> bool:
	if clock < 0.0:
		return true
	var d := fmod(clock - due + Sfx.SCORE_LOOP * 1.5, Sfx.SCORE_LOOP) - Sfx.SCORE_LOOP * 0.5
	return d >= 0.0


func _sting(key: String, cooldown: float) -> void:
	if _t - float(_last_sting.get(key, -1000.0)) < cooldown:
		return
	# The cooldown is spent only if the cue was taken: a dropped warning must
	# not silence the next real one for half a minute.
	if sfx != null and not sfx.stinger(key):
		return
	_last_sting[key] = _t
	_mark(key)


func _mark(label: String) -> void:
	if log_curve:
		marks.append([snappedf(_wall, 0.01), label])


# --- Reading the world --------------------------------------------------------------

## How much an event at a cell counts: near the camera and seen, or near
## the player's buildings, counts fully; far off and unseen, hardly at all.
func _near(x: int, y: int) -> float:
	var dx := float(x) + 0.5 - focus.x
	var dz := float(y) + 0.5 - focus.z
	var cam := 1.0 / (1.0 + (dx * dx + dz * dz) / (NEAR * NEAR))
	if view != null and not view.cell_visible(x, y):
		cam *= 0.25
	return maxf(cam, _base_at(x, y))


func _base_at(x: int, y: int) -> float:
	if _bw == 0:
		return 0.0
	var gx := clampi(x >> 2, 0, _bw - 1)
	var gy := clampi(y >> 2, 0, _bh - 1)
	return _base[gy * _bw + gx]


## Once a second: where the base is, who is near it, the countdown, new
## waves, finished objectives.
func _scan() -> void:
	var wd := world
	_bw = (wd.w + 3) >> 2
	_bh = (wd.h + 3) >> 2
	if _base.size() != _bw * _bh:
		_base.resize(_bw * _bh)
	_base.fill(0.0)
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or wd.b_side[b] != side:
			continue
		var cx := wd.b_x[b] >> 2
		var cy := wd.b_y[b] >> 2
		for oy in range(-2, 3):
			for ox in range(-2, 3):
				var gx := cx + ox
				var gy := cy + oy
				if gx < 0 or gy < 0 or gx >= _bw or gy >= _bh:
					continue
				var r := maxi(absi(ox), absi(oy))
				var v: float = [1.0, 0.8, 0.4][r]
				if v > _base[gy * _bw + gx]:
					_base[gy * _bw + gx] = v
	var team := wd.s_team[side]
	var near := 0.0
	for e in wd.u_top:
		if wd.u_hp[e] <= 0 or wd.s_team[wd.u_side[e]] == team:
			continue
		var bv := _base_at(wd.u_x[e], wd.u_y[e])
		if bv >= 0.4 and wd.unit_seen(team, e):
			var engaged := 1.0 if wd.u_target[e] != -1 else 0.4
			near += (2.0 if wd.uc_kind[wd.u_cls[e]] == Tables.KIND_VEH else 1.0) * bv * engaged
	_threat = clampf(near / 8.0, 0.0, 1.0)
	# Which enemy headquarters the player's troops are close to.
	_hq_engaged.clear()
	for b in wd.b_top:
		if wd.b_hp[b] <= 0 or wd.b_type[b] != Tables.B_HQ or wd.s_team[wd.b_side[b]] == team:
			continue
		for e in wd.u_top:
			if wd.u_hp[e] > 0 and wd.u_side[e] == side and absi(wd.u_x[e] - wd.b_x[b]) < 10 and absi(wd.u_y[e] - wd.b_y[b]) < 10:
				_hq_engaged[b] = true
				break
	var m := wd.mission
	if m == null:
		return
	if m.flags.has("timer_until"):
		var until := int(m.flags["timer_until"])
		var left := float(until - wd.tick) / float(Tables.TICKS_PER_SEC)
		if until != _timer_mark:
			_timer_mark = until
			_timer_total = maxf(left, 1.0)
		push_timer(left, _timer_total)
	elif _timer_left > 0.0:
		push_timer(0.0, 0.0)
	# A new enemy wave (waves that are wiped out leave the list, so each is
	# known by identity, not by count).
	var fresh := false
	for wv: Dictionary in m.waves:
		var known := false
		for s: Dictionary in _waves_seen:
			if is_same(s, wv):
				known = true
				break
		if not known:
			_waves_seen.append(wv)
			fresh = fresh or bool(wv.get("hunt", false))
	if fresh:
		push_wave()
	var done := _count_done()
	if done > _objectives_done:
		push_objective()
	_objectives_done = done


func _count_done() -> int:
	var n := 0
	if world == null or world.mission == null:
		return 0
	for o: Dictionary in world.mission.objectives:
		if bool(o.get("done", false)):
			n += 1
	return n
