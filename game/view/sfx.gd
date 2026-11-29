class_name Sfx
extends Node
## Every sound in the game, and the mixer that keeps a big fight readable.
##
## The sounds are rendered ahead of time by tools/audio_render.py into
## assets/audio/ (nothing is synthesised at start-up any more), their
## loudness calibrated there so the levels below are small trims. World
## sounds come in several variations and at two distances: <key>_n<i> is the
## close recording, crisp and wide; <key>_f<i> is the same event (the same
## shot) heard from far off: the top softened, more of the field's
## reflections. play_at() works out the level, the side of the stereo field,
## the blend of close and far take and a short delay from where the sound is
## relative to where the camera is looking.
##
## Mixing: a fixed pool of voices. Requests are gathered over a frame and
## the closest win: each key has a minimum gap between starts on each side
## of the screen (so a far shot cannot take the turn of a near one, and the
## fight keeps its directions) and a cap on copies at once. When the pool is
## full the least important, most finished voice gives way, but never in
## its first moments, so a tank shot is never lost to a rifle and no attack
## is cut off. World sounds go through a compressor,
## music ducks under the loudest of them, and a limiter on the master stops
## clipping.
##
## Music: the menu has its own calm track; a battle has the adaptive score,
## five stems rendered by tools/music_render.py that play locked together
## (one AudioStreamSynchronized) while a MusicDirector sets each one's level
## from the tension of the fight. Stingers are started so their hit lands
## on a beat of the score.

const DIR := "res://assets/audio/"
const WORLD_VOICES := 32
const UI_VOICES := 4
const PANS: Array[float] = [-0.9, -0.6, -0.3, 0.0, 0.3, 0.6, 0.9]

## key: [near variations, far variations, priority, level dB, min gap s
##       (per side of the screen), most at once, reach (world units;
##       beyond it, silent), far from (the middle of the close-to-far blend)]
## Levels are trims: the files are calibrated by audio_render.py (LOUD).
const WORLD := {
	"rifle": [6, 6, 30, 0.0, 0.07, 8, 40.0, 20.0],
	"mg": [6, 6, 40, 0.0, 0.09, 5, 44.0, 20.0],
	"bunker": [5, 5, 45, 0.0, 0.12, 3, 46.0, 21.0],
	"sniper": [4, 4, 50, 0.0, 0.12, 3, 52.0, 22.0],
	"autocannon": [5, 5, 55, 0.0, 0.14, 4, 54.0, 22.0],
	"launcher": [4, 4, 62, 0.0, 0.12, 3, 50.0, 22.0],
	"rocket": [5, 5, 70, 0.0, 0.1, 5, 66.0, 23.0],
	"atgun": [4, 4, 84, 0.0, 0.08, 3, 90.0, 23.0],
	"cannon": [5, 5, 85, 0.0, 0.08, 4, 90.0, 23.0],
	"boom_small": [6, 6, 60, 0.0, 0.08, 5, 66.0, 23.0],
	"boom_small_m": [6, 6, 60, 0.0, 0.08, 4, 66.0, 23.0],   ## ...on armour: the same blast, steel in it
	"boom_small_w": [6, 6, 60, 0.0, 0.08, 4, 66.0, 23.0],   ## ...on a building: masonry in it
	"boom": [5, 5, 80, 0.0, 0.1, 4, 110.0, 24.0],
	"boom_m": [5, 5, 80, 0.0, 0.1, 3, 110.0, 24.0],
	"boom_w": [5, 5, 80, 0.0, 0.1, 3, 110.0, 24.0],
	"boom_veh": [4, 4, 90, 0.0, 0.15, 3, 130.0, 24.0],
	"boom_big": [4, 4, 100, 0.0, 0.25, 2, 100000.0, 26.0],
	"collapse": [4, 4, 72, 0.0, 0.25, 2, 70.0, 24.0],
	"clang": [4, 0, 25, 0.0, 0.1, 2, 22.0, 0.0],
	"hit_dirt": [5, 0, 10, 0.0, 0.05, 3, 16.0, 0.0],
	"hit_wall": [5, 0, 11, 0.0, 0.05, 3, 16.0, 0.0],
	"hit_metal": [6, 0, 14, 0.0, 0.06, 3, 18.0, 0.0],
	"hit_shell": [5, 0, 35, 0.0, 0.06, 4, 30.0, 0.0],
	"fall": [5, 0, 8, -17.3, 0.08, 2, 13.0, 0.0],
	"place": [3, 0, 50, -13.5, 0.12, 2, 30.0, 0.0]
}
## The whole battle, on the World bus: the files are calibrated quiet (a rifle
## shot is -27 LUFS) so the loudest keep their peaks; this brings it up.
const WORLD_DB := 6.0
## World units either side of "far from" over which the close and far takes
## cross (both play, the same shot, at complementary levels).
const FAR_BAND := 5.0
## A voice is never taken from a sound younger than this (its attack)...
const PROTECT := 0.09
## ...or, for bursts, until their last round and its body are out: the
## pattern of rounds is how the gun is known.
## Heavy guns and blasts keep their body (150-220 ms) and rockets the part
## of the motor that tells a launcher from a rocket truck (round-5 review).
const PROTECT_KEY := {"mg": 0.24, "bunker": 0.21, "autocannon": 0.25, "launcher": 0.3, "rocket": 0.32,
	"cannon": 0.18, "atgun": 0.15, "boom_small": 0.15, "boom_small_m": 0.15, "boom_small_w": 0.15, "boom": 0.18, "boom_m": 0.18,
	"boom_w": 0.18, "boom_veh": 0.22, "boom_big": 0.22, "collapse": 0.2}
## The last take of these is a rare variant (an armour hit that ricochets),
## played by chance this often instead of in the shuffle.
const RARE := {"hit_metal": 0.08}
## key: level dB. One file each; these never vary and never pan.
const UI := {
	"click": 0.0, "select": -2.0, "order": -2.0, "error": -2.0, "done": -4.0, "ready": -2.0,
	"coin": -4.0, "alert": -1.0, "intel": -3.0, "win": -2.0, "lose": -2.0
}
const PLAYED := 0
const TOO_SOON := 1
const NO_VOICE := 2
const STOLE := 3
const MUSIC_DB := -13.0
const AMBIENCE_DB := -12.0
## The battle score: stems in the order MusicDirector numbers its layers.
const SCORE_STEMS: PackedStringArray = ["mus_bed", "mus_pulse", "mus_drive", "mus_high", "mus_rise", "mus_clock"]
const SCORE_DB := -4.0
const SCORE_BEAT := 0.5          ## 120 beats a minute.
const SCORE_BAR := 2.0
const SCORE_LOOP := 64.0         ## 32 bars; every stem is exactly this long.
const MUSIC_FADE := 1.6          ## Seconds to cross between the menu track and the score.
## name: [file, seconds from the start of the file to its main hit, level dB,
##        priority, how far the score steps back under it (dB)]
const STINGERS := {
	"wave": ["stg_wave", 1.0, -6.5, 1, 3.0], "attack": ["stg_attack", 0.0, -5.0, 2, 3.0],
	"objective": ["stg_objective", 0.0, -4.0, 3, 9.0],
	"victory": ["stg_victory", 0.0, -6.0, 9, 0.0], "defeat": ["stg_defeat", 0.0, -3.0, 9, 0.0]
}
const STING_GAP := 5.0           ## Seconds between two cues (the finale excepted).
const STING_STALE := 1.5         ## A cue that cannot start within this long is dropped.
## World sounds that push the music down for a moment when they are close.
const DUCKERS := {"boom_big": 5.0, "boom_veh": 3.5, "cannon": 2.0, "atgun": 2.0, "boom": 2.5, "boom_m": 2.5, "boom_w": 2.5}

var enabled: bool = true:
	set(v):
		enabled = v
		if not v:
			_silence()
		elif _want_music or _want_air:
			music(_want_music)
## Counts per key since start, for tools: [played, skipped because the same
## sound had only just started, lost because every voice was busy with
## something more important, took a voice from another sound].
var stats: Dictionary = {}

var _streams: Dictionary = {}     # key -> [near streams, far streams]
var _pending: Dictionary = {}
var _paths: Dictionary = {}       # file name -> resource path being read
var _loaded: bool = false
var _voices: Array[AudioStreamPlayer] = []
var _v_key: PackedStringArray = []
var _v_prio: PackedFloat32Array = []
var _v_start: PackedFloat32Array = []
var _v_len: PackedFloat32Array = []
var _v_event: PackedInt32Array = []   ## Which logical event a voice belongs to (a close and a far take share one).
var _v_guard: PackedFloat32Array = [] ## Seconds from its start during which the voice may not be taken.
var _event: int = 0
var _ui: Array[AudioStreamPlayer] = []
var _ui_next: int = 0
var _last: Dictionary = {}
var _last_var: Dictionary = {}
var _queue: Array = []            # [due, key, variation, far, gain dB, pan index, priority]
var _req: Array = []              # This frame's play_at() requests: [key, gain dB, pan index, side, d, priority]
var _last_side: Dictionary = {}   # key -> [last start left, centre, right]
var _bags: Dictionary = {}        # key -> variations not yet played this round
var _rng := RandomNumberGenerator.new()
var _music: AudioStreamPlayer
var _ambience: AudioStreamPlayer
var _score: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _sting: AudioStreamPlayer
var _sting_old: AudioStreamPlayer   ## A cue being cut short fades out here.
var _want_music: bool = false
var _want_air: bool = false
var _score_on: bool = false           ## A battle owns the score.
var _score_owner: Object = null
var _score_done: bool = false         ## The finale has played; the score stays down.
var _menu_gain: float = 1.0           ## Crossfade, 0..1.
var _score_gain: float = 0.0
var _layer: PackedFloat32Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var _layer_set: PackedFloat32Array = [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0]
var _duck: float = 0.0                ## dB the music is pushed down by now.
var _ducks: Dictionary = {}           ## cause ("blast", "radio", "pause") -> list of [dB, until], each expiring on its own
## Counts the score's starts: a director's pending bar lines belong to one.
var score_epoch: int = 0
var _sting_queue: Array = []          ## [due (game clock), name, asked at]
var _sting_until: float = 0.0
var _sting_last: float = -100.0
var _sting_last_prio: int = 0
var _sting_prio: int = 0
var _sting_duck: float = 0.0          ## dB, smoothed.
var _sting_duck_want: float = 0.0
var _clock: float = 0.0
var _log: bool = false
var _log_t: float = 0.0


func _ready() -> void:
	# Menus still click while the battle is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.seed = 5
	_setup_buses()
	for i in WORLD_VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_voices.append(p)
		_v_key.append("")
		_v_prio.append(0.0)
		_v_start.append(-100.0)
		_v_len.append(0.0)
		_v_event.append(-1)
		_v_guard.append(0.0)
	for i in UI_VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = &"UI"
		add_child(p)
		_ui.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = &"Music"
	_music.volume_db = MUSIC_DB
	add_child(_music)
	_ambience = AudioStreamPlayer.new()
	_ambience.bus = &"Music"
	_ambience.volume_db = AMBIENCE_DB
	add_child(_ambience)
	_score = AudioStreamPlayer.new()
	_score.bus = &"Music"
	_score.volume_db = SCORE_DB
	add_child(_score)
	_sting = AudioStreamPlayer.new()
	_sting.bus = &"Music"
	add_child(_sting)
	_sting_old = AudioStreamPlayer.new()
	_sting_old.bus = &"Music"
	add_child(_sting_old)
	_log = OS.get_cmdline_user_args().has("--sfxlog")
	# Reading a hundred and fifty files takes a moment on a phone, so the
	# engine's loader threads do it while the first frames are drawn.
	for key: String in UI:
		_request(key)
	for key: String in WORLD:
		for v in int(WORLD[key][0]):
			_request("%s_n%d" % [key, v + 1])
		for v in int(WORLD[key][1]):
			_request("%s_f%d" % [key, v + 1])
	_request("music")
	_request("ambience")
	for f: String in SCORE_STEMS:
		_request(f)
	for k: String in STINGERS:
		_request(String(STINGERS[k][0]))


## World sounds are panned by sending each voice to one of seven fixed
## buses, compressed together, and limited on the way out. Built in code so
## the project needs no bus layout file; safe to call twice.
func _setup_buses() -> void:
	if AudioServer.get_bus_index(&"World") >= 0:
		return
	_add_bus(&"World", &"Master")
	var glue := AudioEffectCompressor.new()
	# Gentle: a hard squeeze here lifts every tail between shots, and the
	# battle sounds as if it were in a hall.
	glue.threshold = -10.0
	glue.ratio = 1.6
	glue.attack_us = 8000.0
	glue.release_ms = 120.0
	glue.gain = 0.0
	AudioServer.add_bus_effect(AudioServer.get_bus_index(&"World"), glue)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(&"World"), WORLD_DB)
	for i in PANS.size():
		if is_zero_approx(PANS[i]):
			continue
		_add_bus(_pan_bus(i), &"World")
		var pan := AudioEffectPanner.new()
		pan.pan = PANS[i]
		AudioServer.add_bus_effect(AudioServer.get_bus_index(_pan_bus(i)), pan)
	_add_bus(&"UI", &"Master")
	_add_bus(&"Music", &"Master")
	# No sidechain on the music: a dense fight would hold the score down
	# exactly when it has to carry the battle. Big blasts and radio lines
	# duck it explicitly instead (duck_music()).
	var wall := AudioEffectHardLimiter.new()
	# Sample peaks under -2.5 dBFS keep the reconstructed (true) peaks
	# under about -1 dBTP.
	wall.ceiling_db = -2.5
	wall.pre_gain_db = 0.0
	wall.release = 0.12
	AudioServer.add_bus_effect(0, wall)


func _add_bus(bus: StringName, send: StringName) -> void:
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus)
	AudioServer.set_bus_send(i, send)


func _pan_bus(i: int) -> StringName:
	return &"World" if is_zero_approx(PANS[i]) else StringName("WorldPan%d" % i)


func _request(file: String) -> void:
	for ext: String in [".wav", ".ogg"]:
		var path := DIR + file + ext
		if ResourceLoader.exists(path):
			if ResourceLoader.load_threaded_request(path, "AudioStream") == OK:
				_paths[file] = path
			return
	push_warning("Sfx: no sound file for %s" % file)


## True when no requested file is still being read.
func _all_read() -> bool:
	for file: String in _paths:
		if ResourceLoader.load_threaded_get_status(_paths[file]) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
	return true


func _take(file: String) -> AudioStream:
	if not _paths.has(file):
		return null
	return ResourceLoader.load_threaded_get(_paths[file]) as AudioStream


func _collect() -> void:
	for key: String in UI:
		_pending[key] = [[_take(key)], []]
	for key: String in WORLD:
		var row: Array = WORLD[key]
		var near: Array = []
		var far: Array = []
		for v in int(row[0]):
			near.append(_take("%s_n%d" % [key, v + 1]))
		for v in int(row[1]):
			far.append(_take("%s_f%d" % [key, v + 1]))
		_pending[key] = [near, far]
	_pending["music"] = [[_take("music")], []]
	_pending["ambience"] = [[_take("ambience")], []]
	for f: String in SCORE_STEMS:
		_pending[f] = [[_take(f)], []]
	for k: String in STINGERS:
		var f := String(STINGERS[k][0])
		_pending[f] = [[_take(f)], []]
	_finish()


func _finish() -> void:
	_streams = _pending
	_loaded = true
	for key: String in ["music", "ambience"]:
		var s: AudioStream = _streams[key][0][0]
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
	_music.stream = _streams["music"][0][0]
	_ambience.stream = _streams["ambience"][0][0]
	# The score: every stem in one synchronised stream, so they can never
	# drift apart; each one's level is set live.
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = SCORE_STEMS.size()
	for i in SCORE_STEMS.size():
		var st: AudioStream = _streams[SCORE_STEMS[i]][0][0]
		if st is AudioStreamOggVorbis:
			(st as AudioStreamOggVorbis).loop = true
		_sync.set_sync_stream(i, st)
		_sync.set_sync_stream_volume(i, -80.0)
	_score.stream = _sync
	if _want_air or _want_music:
		music(_want_music)


## True once the files are read; before that every play() is silently skipped.
func ready_to_play() -> bool:
	return _loaded


func keys() -> PackedStringArray:
	var out: PackedStringArray = []
	for key: String in UI:
		out.append(key)
	for key: String in WORLD:
		out.append(key)
	return out


## Music on or off (the player's setting). The menu's track or the battle's
## score, whichever is wanted, and the battlefield air under it.
func music(on: bool) -> void:
	_want_music = on
	# The battlefield air is sound, not music: it starts with the first call
	# and only the Sound setting silences it.
	_want_air = true
	if not _loaded:
		return
	if enabled and not _ambience.playing and _ambience.stream != null:
		_ambience.play()
	if on and enabled:
		_music_players()
	elif not on:
		_music.stop()
		_score.stop()
		_sting.stop()
		_sting_old.stop()
		_sting_queue.clear()


## Starts whichever music player should be heard and is not playing yet.
func _music_players() -> void:
	if not _want_music or not enabled or not _loaded:
		return
	if _score_on and not _score_done:
		if not _score.playing and _score.stream != null:
			_score_gain = 0.0
			_layer_set.fill(-1.0)
			_score.volume_db = -80.0
			_score.play()
			score_epoch += 1
	elif not _score_on:
		if not _music.playing and _music.stream != null:
			_music.volume_db = -80.0
			_music.play()


## A battle takes over the music: the menu track fades out and the score
## starts from its first bar with only its bed. owner is whoever calls
## score_end() later (a newer battle may have taken over by then).
func score_begin(owner: Object) -> void:
	_score_owner = owner
	_score_on = true
	_score_done = false
	_layer.fill(0.0)
	_layer[0] = 1.0
	_sting_queue.clear()
	if _loaded and _score.playing:
		_score.stop()
	_music_players()


func score_end(owner: Object) -> void:
	if owner != _score_owner:
		return
	_score_owner = null
	_score_on = false
	_sting_queue.clear()
	_music_players()


## The level of one stem of the score, 0..1 (MusicDirector moves it smoothly).
func score_layer(i: int, gain: float) -> void:
	_layer[i] = gain
	# Applied at once, not on Sfx's next frame: an entry's gain must be in
	# place at the line it was scheduled for, whichever node runs first.
	if _score != null and _score.playing and absf(gain - _layer_set[i]) > 0.004:
		_layer_set[i] = gain
		_sync.set_sync_stream_volume(i, linear_to_db(maxf(gain, 0.00001)))


## Seconds into the score's loop at the point being mixed now, or -1 when
## it is not playing. Anything started or changed now enters the mix at this
## point, so this is the clock to schedule against (what is heard lags it by
## the output latency, and so does everything scheduled, together).
func score_clock() -> float:
	if not _loaded or not _score.playing:
		return -1.0
	var t := _score.get_playback_position() + AudioServer.get_time_since_last_mix()
	return fposmod(t, SCORE_LOOP)


## A short musical cue over the score, started so its hit lands on the next
## beat. Silent when music is off or no score is playing. Cues do not
## pile up: one waiting cue at a time (the more important wins), none within
## STING_GAP of the last, and one that cannot start soon is dropped.
## Returns whether the cue was taken (queued to play); the director spends
## its cooldown only then.
func stinger(name: String) -> bool:
	if not enabled or not _want_music or not STINGERS.has(name) or _score_done or not _loaded:
		return false
	var row: Array = STINGERS[name]
	if _streams.get(String(row[0]), [[null]])[0][0] == null:
		return false
	var now := _now()
	if now - _sting_last < STING_GAP and int(row[3]) <= _sting_last_prio:
		return false
	for q: Array in _sting_queue:
		if int(STINGERS[String(q[1])][3]) >= int(row[3]):
			return false
	_sting_queue.clear()
	_sting_queue.append([now + _beat_wait(float(row[1])), name, now])
	return true


## Seconds to wait so that a cue whose hit is hit seconds into it lands its
## hit on the next beat of the score (0 when no score is playing).
func _beat_wait(hit: float) -> float:
	var clock := score_clock()
	if clock < 0.0:
		return 0.0
	var at := ceilf((clock + hit + 0.03) / SCORE_BEAT) * SCORE_BEAT
	return at - hit - clock


## The battle ended: the score falls away under the victory or defeat cue,
## which lands on the next beat (with music off, the short interface sounds
## play instead).
func score_finale(won: bool) -> void:
	if not enabled:
		return
	if _want_music and _loaded and _score.playing and not _score_done:
		_sting_queue.clear()
		var name := "victory" if won else "defeat"
		_sting_queue.append([_now() + minf(_beat_wait(0.0), 0.5), name, _now()])
	else:
		play("win" if won else "lose", 2.0)


func _play_sting(name: String, late: float = 0.0) -> void:
	var row: Array = STINGERS[name]
	var st: AudioStream = _streams.get(String(row[0]), [[null]])[0][0]
	if st == null:
		return
	if _sting.playing:
		# A cue still sounding is cut short with a quick fade, not a click.
		var tmp := _sting_old
		_sting_old = _sting
		_sting = tmp
	_sting.stream = st
	_sting.volume_db = float(row[2])
	# Started a little after its moment (frames are not samples): a cue with
	# a lead-in starts that far into it, so its hit still lands on the beat;
	# a cue that opens on its hit keeps its attack whole (a few ms late).
	var hit := float(row[1])
	_sting.play(clampf(late, 0.0, minf(0.1, hit * 0.5)) if hit > 0.05 else 0.0)
	_sting_last = _now()
	_sting_prio = int(row[3])
	_sting_last_prio = int(row[3])
	if int(row[3]) >= 9:
		_score_done = true
	# The score steps back while the cue speaks.
	_sting_until = _now() + st.get_length() * 0.6
	_sting_duck_want = float(row[4])


## Pushes the music down by amount dB for at least hold seconds, then lets
## it come back up (down in about 20 ms, back up in about half a second).
## Each cause keeps its own depth and time; the deepest active one wins.
func duck_music(amount: float, hold: float, cause: String = "blast") -> void:
	var now := _now()
	# Each request keeps its own depth and end: a small blast after a big
	# one does not stretch the big one's depth (round-4/5 review).
	var list: Array = _ducks.get(cause, [])
	list = list.filter(func(r: Array) -> bool: return now <= float(r[1]))
	list.append([amount, now + hold])
	_ducks[cause] = list


## Drops any cue still waiting (the game was paused: a warning would be stale).
func cancel_stingers() -> void:
	_sting_queue.clear()


## Every frame: crossfades, ducking, stem levels, due stingers.
func _mix_music(dt: float) -> void:
	if not _loaded:
		return
	var now := _now()
	var score_want := 1.0 if (_score_on and not _score_done) else 0.0
	var menu_want := 0.0 if _score_on else 1.0
	_score_gain = move_toward(_score_gain, score_want, dt / (MUSIC_FADE * (1.0 if score_want > 0.0 else 0.8)))
	_menu_gain = move_toward(_menu_gain, menu_want, dt / MUSIC_FADE)
	var duck_want := 0.0
	for cause: String in _ducks:
		for r: Array in _ducks[cause]:
			if now <= float(r[1]):
				duck_want = maxf(duck_want, float(r[0]))
	# Down fast, back up smoothly.
	_duck = move_toward(_duck, duck_want, dt * (200.0 if duck_want > _duck else 8.0))
	if now > _sting_until:
		_sting_duck_want = 0.0
		_sting_prio = 0
	_sting_duck = move_toward(_sting_duck, _sting_duck_want, dt * (90.0 if _sting_duck_want > _sting_duck else 4.0))
	var sting_duck := _sting_duck
	if _sting_old.playing:
		_sting_old.volume_db -= dt * 600.0
		if _sting_old.volume_db < -60.0:
			_sting_old.stop()
	if _music.playing:
		_music.volume_db = MUSIC_DB - _duck + linear_to_db(maxf(_menu_gain, 0.0001))
		if _menu_gain <= 0.0:
			_music.stop()
	if _score.playing:
		_score.volume_db = SCORE_DB - _duck - sting_duck + linear_to_db(maxf(_score_gain, 0.0001))
		for i in SCORE_STEMS.size():
			var g := _layer[i]
			if absf(g - _layer_set[i]) > 0.004:
				_layer_set[i] = g
				_sync.set_sync_stream_volume(i, linear_to_db(maxf(g, 0.00001)))
		if _score_gain <= 0.0 and score_want <= 0.0:
			_score.stop()
	_music_players()
	var i := 0
	while i < _sting_queue.size():
		var q: Array = _sting_queue[i]
		# Half a frame early is closer than half a frame late.
		if float(q[0]) <= now + dt * 0.5:
			_sting_queue.remove_at(i)
			var name := String(q[1])
			var final := int(STINGERS[name][3]) >= 9
			if _want_music and enabled and (final or not _score_done) and (final or now - float(q[2]) < STING_STALE):
				_play_sting(name, now - float(q[0]))
		else:
			i += 1


func _silence() -> void:
	_queue.clear()
	for p in _voices:
		p.stop()
	for p in _ui:
		p.stop()
	if _music != null:
		_music.stop()
		_ambience.stop()
		_score.stop()
		_sting.stop()
		_sting_old.stop()
		_sting_queue.clear()


## Game time, counted here so that rate limits follow the game clock (and
## a recorded movie sounds the same as live play).
func _now() -> float:
	return _clock


func _count(key: String, slot: int) -> void:
	if not stats.has(key):
		stats[key] = [0, 0, 0, 0]
	stats[key][slot] += 1


## Plays a sound at the centre of the field: interface sounds, and world
## sounds that have no place. min_gap is the shortest time between two
## starts of the same key.
func play(key: String, volume_db: float = 0.0, min_gap: float = 0.04) -> void:
	if not enabled or not _streams.has(key):
		return
	var now := _now()
	if now - float(_last.get(key, -100.0)) < min_gap:
		_count(key, TOO_SOON)
		return
	if UI.has(key):
		_last[key] = now
		var s: AudioStream = _streams[key][0][0]
		if s == null:
			return
		var p := _ui[_ui_next]
		_ui_next = (_ui_next + 1) % UI_VOICES
		p.stream = s
		p.volume_db = float(UI[key]) + volume_db
		p.play()
		_count(key, PLAYED)
	elif WORLD.has(key):
		var row: Array = WORLD[key]
		if now - float(_last.get(key, -100.0)) < float(row[4]):
			_count(key, TOO_SOON)
			return
		_last[key] = now
		_start(key, _pick_var(key), 0.0, float(row[3]) + volume_db, PANS.size() / 2, float(row[2]) + volume_db)


## A sound somewhere on the field. focus is the point the camera looks at.
## Near the focus it is the close recording at full level; further off it
## is quieter, blends into the distant recording of the same shot, arrives a
## little late and finally fades out at the sound's reach. Left and right
## follow the screen. Requests are gathered and the closest of each frame
## are played (see _flush()).
func play_at(key: String, pos: Vector3, focus: Vector3, volume_db: float = 0.0) -> void:
	if not enabled or not WORLD.has(key) or not _streams.has(key):
		return
	var row: Array = WORLD[key]
	var off := pos - focus
	off.y = 0.0
	var d := off.length()
	var pan := 0.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		var cd := cam.global_position.distance_to(focus)
		pan = clampf(off.dot(cam.global_basis.x) / maxf(cd * 0.6, 1.0), -1.0, 1.0)
		# Pulled back, the whole field is further from the ear.
		d += maxf(0.0, cd - 17.0) * 0.4
	var reach: float = row[6]
	if d >= reach:
		return
	var gain := -8.0 * log(1.0 + maxf(0.0, d - 4.0) / 9.0) / log(2.0)
	gain -= 18.0 * smoothstep(reach * 0.55, reach, d)
	var pi := clampi(int(round((pan * 0.9 + 0.9) / 0.3)), 0, PANS.size() - 1)
	var side := 0 if pan < -0.33 else (2 if pan > 0.33 else 1)
	_req.append([key, float(row[3]) + volume_db + gain, pi, side, d, float(row[2]) + volume_db + gain * 0.8])


## This frame's requests, loudest first: each key may start again on a side
## of the screen once its gap has passed there; the turn is spent only when
## the sound really starts (or is queued to arrive late).
func _flush() -> void:
	if _req.is_empty():
		return
	_req.sort_custom(func(a: Array, b: Array) -> bool: return float(a[1]) > float(b[1]))
	var now := _now()
	for r: Array in _req:
		var key: String = r[0]
		var row: Array = WORLD[key]
		if not _last_side.has(key):
			_last_side[key] = PackedFloat32Array([-100.0, -100.0, -100.0])
		var sides: PackedFloat32Array = _last_side[key]
		var side: int = r[3]
		if now - sides[side] < float(row[4]):
			_count(key, TOO_SOON)
			continue
		var level: float = r[1]
		var d: float = r[4]
		# Close and far takes of the same shot, crossed over FAR_BAND.
		var farness := 0.0
		if int(row[1]) > 0:
			farness = clampf((d - float(row[7])) / (2.0 * FAR_BAND) + 0.5, 0.0, 1.0)
		var v := _pick_var(key)
		# Sound is slower than light: far events are seen, then heard.
		var delay := clampf((d - 10.0) * 0.012, 0.0, 0.5)
		var ok := true
		if delay > 0.03:
			_queue.append([now + delay, key, v, farness, level, r[2], r[5]])
		else:
			ok = _start(key, v, farness, level, r[2], r[5])
		if ok:
			sides[side] = now
			_last_side[key] = sides
			_last[key] = now
	_req.clear()


## The next variation from a shuffled bag: every take is heard before any
## comes round again, and never the same one twice running.
func _pick_var(key: String) -> int:
	var n := int(WORLD[key][0])
	if RARE.has(key):
		if _rng.randf() < float(RARE[key]):
			return n - 1
		n -= 1
	var bag: Array = _bags.get(key, [])
	if bag.is_empty():
		for i in n:
			bag.append(i)
		bag.shuffle()
		if n > 1 and int(bag[bag.size() - 1]) == int(_last_var.get(key, -1)):
			bag.reverse()
	var v: int = bag.pop_back()
	_bags[key] = bag
	_last_var[key] = v
	return v


func _process(dt: float) -> void:
	_clock += dt
	if not _loaded and _all_read():
		_collect()
	_mix_music(dt)
	_flush()
	if not _queue.is_empty():
		var now := _now()
		var i := 0
		while i < _queue.size():
			var q: Array = _queue[i]
			if float(q[0]) <= now:
				_queue.remove_at(i)
				if enabled:
					_start(q[1], q[2], q[3], q[4], q[5], q[6])
			else:
				i += 1
	if _log:
		_log_t += dt
		if _log_t >= 5.0:
			_log_t = 0.0
			print_stats()


func print_stats() -> void:
	var names := stats.keys()
	names.sort()
	var parts: PackedStringArray = []
	for key: String in names:
		parts.append("%s %d/%d/%d/%d" % [key, stats[key][0], stats[key][1], stats[key][2], stats[key][3]])
	print("SFX played/too-soon/no-voice/stole: ", ", ".join(parts))


## Starts variation v of key as one logical event; farness 0 is the close
## take alone, 1 the far take alone. Between them both play at linear
## (amplitude) weights: the takes are the same shot, so their direct sound
## adds coherently and the level holds through the blend. Both tiers get a
## voice or, if only one can, that one plays alone at full weight. Returns
## whether anything started.
func _start(key: String, v: int, farness: float, level_db: float, pan_i: int, prio: float) -> bool:
	var near_bank: Array = _streams[key][0]
	var far_bank: Array = _streams[key][1]
	if far_bank.is_empty():
		farness = 0.0
	var w := PackedFloat32Array([1.0 - farness, farness])
	var slots := PackedInt32Array([-1, -1])
	for tier in 2:
		if w[tier] < 0.03:
			continue
		slots[tier] = _pick_voice(key, prio, slots[0])
	if slots[0] < 0 and slots[1] < 0:
		_count(key, NO_VOICE)
		return false
	if slots[0] < 0 or slots[1] < 0:
		w = PackedFloat32Array([1.0, 0.0]) if slots[0] >= 0 else PackedFloat32Array([0.0, 1.0])
	elif w[1] > 0.0:
		# Linear weights on the shared direct sound dip about 0.4-0.85 dB
		# mid-blend (measured); this takes it back to within about 0.3 dB.
		level_db += 2.4 * w[0] * w[1]
	# Big guns and blasts vary less in pitch: their size is their identity.
	var big := int(WORLD[key][2]) >= 60
	var pitch := _rng.randf_range(0.98, 1.02) if big else _rng.randf_range(0.965, 1.035)
	_event += 1
	var started := false
	# The panner folds the far channel into the near one, which adds level;
	# take it back so a sound is no louder at the edge of the screen.
	var pan_cut := 15.0 * log(1.0 + absf(PANS[pan_i])) / log(10.0)
	for tier in 2:
		var slot := slots[tier]
		if slot < 0 or w[tier] <= 0.0:
			continue
		var bank: Array = near_bank if tier == 0 else far_bank
		var s: AudioStream = bank[v % bank.size()]
		if s == null:
			continue
		var p := _voices[slot]
		p.stream = s
		p.bus = _pan_bus(pan_i)
		p.volume_db = level_db + linear_to_db(w[tier]) - pan_cut
		p.pitch_scale = pitch
		p.play()
		_v_key[slot] = key
		_v_prio[slot] = prio
		_v_start[slot] = _now()
		_v_len[slot] = maxf(s.get_length() / pitch, 0.05)
		_v_event[slot] = _event
		_v_guard[slot] = float(PROTECT_KEY.get(key, PROTECT)) / pitch
		started = true
	# Big blasts push the music down as they are heard, by how loud the
	# whole event is (both takes of a blend together, not the louder one).
	var heard := level_db - pan_cut
	if started and DUCKERS.has(key) and heard > -9.0:
		duck_music(float(DUCKERS[key]) * clampf(1.0 + heard / 9.0, 0.0, 1.0), 0.25)
	_count(key, PLAYED)
	return true


## A free voice if there is one. Otherwise the copy of this same sound that
## is furthest along (when the key already has its share of events and the
## newcomer matters more than what is left of it), or the voice that matters
## least: low priority, mostly played out. A voice in its guard time (the
## attack, a burst's rounds) is never taken; nor is skip (a voice this event
## already took). Returns -1 when nothing may give way.
func _pick_voice(key: String, prio: float, skip: int = -1) -> int:
	var now := _now()
	var most: int = WORLD[key][5]
	var events: Dictionary = {}
	var oldest := -1
	var free := -1
	var worst := -1
	var worst_score := INF
	for i in WORLD_VOICES:
		if i == skip:
			continue
		var age := now - _v_start[i]
		var done := age / maxf(_v_len[i], 0.05)
		if done >= 1.0 or not _voices[i].playing:
			if free < 0:
				free = i
			continue
		var young := age < _v_guard[i]
		var score := _v_prio[i] - 110.0 * done
		if _v_key[i] == key:
			events[_v_event[i]] = true
			if not young and (oldest < 0 or _v_start[i] < _v_start[oldest]):
				oldest = i
		if young:
			continue
		# The tail of a sound is worth much less than its start.
		if score < worst_score:
			worst_score = score
			worst = i
	if events.size() >= most:
		if oldest < 0 or _v_prio[oldest] - 110.0 * (now - _v_start[oldest]) / maxf(_v_len[oldest], 0.05) > prio:
			return -1
		_count(key, STOLE)
		_retire(oldest)
		return oldest
	if free >= 0:
		return free
	if worst >= 0 and worst_score < prio:
		_count(key, STOLE)
		_retire(worst)
		return worst
	return -1


## A voice is being taken: the other take of the same event (its near or
## far half) stops with it, so an event goes as a whole and its partner's
## voice is free for the newcomer, rather than a lone half playing on.
func _retire(slot: int) -> void:
	var ev := _v_event[slot]
	for i in WORLD_VOICES:
		if i != slot and _v_event[i] == ev and _voices[i].playing:
			_voices[i].stop()
			_v_len[i] = 0.0
