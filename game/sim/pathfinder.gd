class_name Pathfinder
extends RefCounted
## A* over the cell grid, eight directions, no cutting corners. One instance
## is reused for every search so nothing is allocated per call except the
## result.

const MAX_EXPAND := 4200
const DX: Array[int] = [1, 1, 0, -1, -1, -1, 0, 1]
const DY: Array[int] = [0, 1, 1, 1, 0, -1, -1, -1]

var w: int
var h: int
var _g: PackedInt32Array
var _came: PackedInt32Array
var _seen: PackedInt32Array
var _closed: PackedInt32Array
var _stamp: int = 0
var _heap: PackedInt64Array = []


func _init(width: int, height: int) -> void:
	w = width
	h = height
	_g.resize(w * h)
	_came.resize(w * h)
	_seen.resize(w * h)
	_closed.resize(w * h)


## cost: ticks to enter each cell for this kind of unit, 0 when blocked.
## blocked: non-zero where a building stands. units: non-zero where a
## standing unit should be walked around (may be empty).
## Returns the cells to walk, first step first. Empty when already there
## or boxed in. If the goal cannot be reached, leads to the closest cell.
## limit caps the cells looked at, for short local searches.
func find(cost: PackedInt32Array, blocked: PackedInt32Array, units: PackedByteArray, sx: int, sy: int, gx: int, gy: int, limit: int = MAX_EXPAND) -> PackedInt32Array:
	var out: PackedInt32Array = []
	var start := sy * w + sx
	var goal := gy * w + gx
	if start == goal:
		return out
	_stamp += 1
	var n := w * h
	var use_units := not units.is_empty()
	_heap.clear()
	_g[start] = 0
	_seen[start] = _stamp
	_came[start] = -1
	_push((_h(sx, sy, gx, gy) as int) * n + start)
	var best := start
	var best_h := _h(sx, sy, gx, gy)
	var expanded := 0
	var found := false
	while not _heap.is_empty():
		var top := _pop()
		var c := top % n
		if _closed[c] == _stamp:
			continue
		_closed[c] = _stamp
		if c == goal:
			found = true
			break
		expanded += 1
		if expanded > limit:
			break
		var cx := c % w
		var cy := c / w
		var gc := _g[c]
		for d in 8:
			var nx := cx + DX[d]
			var ny := cy + DY[d]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			var ni := ny * w + nx
			if _closed[ni] == _stamp:
				continue
			var step := cost[ni]
			if step == 0 or blocked[ni] != 0:
				continue
			if use_units and units[ni] != 0 and ni != goal:
				continue
			if d & 1:
				var a := cy * w + nx
				var b := ny * w + cx
				if cost[a] == 0 or blocked[a] != 0 or cost[b] == 0 or blocked[b] != 0:
					continue
				step = step * 14
			else:
				step = step * 10
			var ng := gc + step
			if _seen[ni] != _stamp or ng < _g[ni]:
				_seen[ni] = _stamp
				_g[ni] = ng
				_came[ni] = c
				var hh := _h(nx, ny, gx, gy)
				if hh < best_h:
					best_h = hh
					best = ni
				_push((ng + hh) * n + ni)
	var end := goal if found else best
	if end == start:
		return out
	var c2 := end
	while c2 != start:
		out.append(c2)
		c2 = _came[c2]
	out.reverse()
	return out


func _h(x: int, y: int, gx: int, gy: int) -> int:
	var dx := absi(x - gx)
	var dy := absi(y - gy)
	var lo := mini(dx, dy)
	return (lo * 14 + (maxi(dx, dy) - lo) * 10) * 3


func _push(v: int) -> void:
	_heap.append(v)
	var i := _heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if _heap[p] <= v:
			break
		_heap[i] = _heap[p]
		i = p
	_heap[i] = v


func _pop() -> int:
	var top := _heap[0]
	var last := _heap[_heap.size() - 1]
	_heap.resize(_heap.size() - 1)
	var size := _heap.size()
	if size > 0:
		var i := 0
		while true:
			var l := i * 2 + 1
			if l >= size:
				break
			var r := l + 1
			var m := l
			if r < size and _heap[r] < _heap[l]:
				m = r
			if _heap[m] >= last:
				break
			_heap[i] = _heap[m]
			i = m
		_heap[i] = last
	return top
