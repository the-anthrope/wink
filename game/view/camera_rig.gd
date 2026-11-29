class_name CameraRig
extends Node3D
## A tilted camera that looks at a point on the ground. Pan and zoom are
## eased, panning keeps a little momentum, and explosions can shake it.

const PITCH := deg_to_rad(54.0)
const BASE_DIST := 17.0          ## 100% zoom.
const MIN_DIST := BASE_DIST / 1.5  ## 150%, the closest (owner: "zooming it at 150%")
const MAX_DIST := BASE_DIST / 0.7  ## 70%, the furthest (owner: "50% zoom is getting too small")

var cam: Camera3D
var focus: Vector3 = Vector3.ZERO
var dist: float = 22.0
var want_dist: float = 22.0
var bounds: Vector2 = Vector2(64, 64)
var ground: Callable

var _vel: Vector2 = Vector2.ZERO
var _glide: Vector3
var _gliding: bool = false
var _shake: float = 0.0
var _time: float = 0.0
var _jitter: Vector3 = Vector3.ZERO


func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 32.0
	cam.near = 0.5
	cam.far = 220.0
	add_child(cam)
	_apply(0.0)


func world_per_pixel() -> float:
	var hgt := get_viewport().get_visible_rect().size.y
	return 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) / maxf(hgt, 1.0)


## Drag the ground with a finger: the point under the finger stays under it.
func pan_pixels(delta: Vector2, dt: float) -> void:
	var k := world_per_pixel()
	var move := Vector2(-delta.x * k, -delta.y * k / sin(PITCH))
	focus.x += move.x
	focus.z += move.y
	_gliding = false
	if dt > 0.0:
		_vel = _vel.lerp(move / dt, 0.5)
	_clamp()


## Mouse grab: the ground point that was under the pointer when the drag
## began stays exactly under it. No momentum: a mouse puts the map where it
## is put.
func grab(anchor: Vector3, screen: Vector2) -> void:
	var g := ground_at(screen)
	focus.x += anchor.x - g.x
	focus.z += anchor.z - g.z
	_vel = Vector2.ZERO
	_gliding = false
	_clamp()
	_place()


## Zoom toward a ground point (the one under the pointer): it stays where
## it is on screen while everything else closes in or opens out round it.
func zoom_at(factor: float, toward: Vector3) -> void:
	var before := want_dist
	zoom_by(factor)
	var k := 1.0 - want_dist / before
	focus.x += (toward.x - focus.x) * k
	focus.z += (toward.z - focus.z) * k
	_gliding = false
	_clamp()


func pan_world(v: Vector2) -> void:
	focus.x += v.x
	focus.z += v.y
	_gliding = false
	_clamp()


func release() -> void:
	pass


func stop() -> void:
	_vel = Vector2.ZERO


func zoom_by(factor: float) -> void:
	want_dist = clampf(want_dist * factor, MIN_DIST, MAX_DIST)


## Zoom as a percentage: 100 is the default view, 200 twice as close.
func zoom_pct() -> int:
	return int(round(BASE_DIST / dist * 100.0))


func jump_to(p: Vector3, instant: bool = false) -> void:
	_vel = Vector2.ZERO
	if instant:
		focus = Vector3(p.x, 0, p.z)
		_gliding = false
		_clamp()
	else:
		_glide = Vector3(p.x, 0, p.z)
		_gliding = true


func add_shake(amount: float) -> void:
	_shake = minf(1.0, maxf(_shake, amount))


func _clamp() -> void:
	focus.x = clampf(focus.x, 1.0, bounds.x - 1.0)
	focus.z = clampf(focus.z, 1.0, bounds.y - 1.0)


func update(dt: float, dragging: bool) -> void:
	_time += dt
	if _gliding:
		focus = focus.lerp(_glide, 1.0 - exp(-9.0 * dt))
		if focus.distance_to(_glide) < 0.05:
			_gliding = false
		_clamp()
	elif not dragging and _vel.length_squared() > 0.01:
		focus.x += _vel.x * dt
		focus.z += _vel.y * dt
		_vel *= exp(-5.5 * dt)
		_clamp()
	dist = lerpf(dist, want_dist, 1.0 - exp(-12.0 * dt))
	_apply(dt)


func _apply(dt: float) -> void:
	var gy := 0.0
	if ground.is_valid():
		gy = maxf(0.0, ground.call(focus.x, focus.z))
	focus.y = lerpf(focus.y, gy, 1.0 - exp(-4.0 * dt)) if dt > 0.0 else gy
	_jitter = Vector3.ZERO
	if _shake > 0.001:
		var s := _shake * _shake * 0.5
		_jitter = Vector3(sin(_time * 71.0) * s, cos(_time * 83.0) * s, sin(_time * 59.0) * s * 0.5)
		_shake = maxf(0.0, _shake - dt * 2.2)
	_place()


## Puts the camera where focus and dist say, as they are now.
func _place() -> void:
	var offset := Vector3(0, sin(PITCH), cos(PITCH)) * dist
	cam.position = focus + offset + _jitter
	cam.look_at(focus + _jitter * 0.5, Vector3.UP)


## Where a screen point meets the ground.
func ground_at(screen: Vector2) -> Vector3:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	var y := focus.y
	var p := o
	for k in 3:
		if absf(d.y) < 0.0001:
			break
		var t := (y - o.y) / d.y
		p = o + d * t
		if ground.is_valid():
			y = ground.call(p.x, p.z)
	return p
