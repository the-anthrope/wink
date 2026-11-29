extends Node
## Where the triangles are: walks the battle's scene after it has settled
## and adds up triangles per kind of thing (by the node path's first
## distinctive part and the node type), counting every instance of a
## MultiMesh. Run with the phone renderer to see the phone's load:
##   godot --path game --rendering-method mobile -- --play --probe

var main: Node


func _ready() -> void:
	_run.call_deferred()


func _tris(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var t := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.size() > 0:
			t += idx.size() / 3
		else:
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			t += v.size() / 3
	return t


func _run() -> void:
	await get_tree().create_timer(5.0).timeout
	var battle: Battle = main.get("battle")
	var totals := {}
	var counts := {}
	var stack: Array[Node] = [battle.view]
	var cache := {}
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var key := ""
		var tri := 0
		if n is MultiMeshInstance3D:
			var mm := (n as MultiMeshInstance3D).multimesh
			if mm == null or not (n as Node3D).is_visible_in_tree():
				continue
			var m := mm.mesh
			if not cache.has(m):
				cache[m] = _tris(m)
			var inst := mm.visible_instance_count if mm.visible_instance_count >= 0 else mm.instance_count
			tri = int(cache[m]) * inst
			var mat: Material = (n as GeometryInstance3D).material_override
			if mat == null and m != null and m.get_surface_count() > 0:
				mat = m.surface_get_material(0)
			var shader := ""
			if mat is ShaderMaterial and (mat as ShaderMaterial).shader != null:
				shader = (mat as ShaderMaterial).shader.resource_path.get_file()
			var cs := "shadow" if (n as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF else "no-shadow"
			key = "mm %s %s  %d x %d tris  aabb %s" % [shader, cs, inst, int(cache[m]), str(m.get_aabb().size.snapped(Vector3(0.01, 0.01, 0.01)))]
		elif n is MeshInstance3D:
			if not (n as Node3D).is_visible_in_tree():
				continue
			var m2 := (n as MeshInstance3D).mesh
			if not cache.has(m2):
				cache[m2] = _tris(m2)
			tri = int(cache[m2])
			var p := String(n.get_parent().name)
			key = "mesh under " + (p if not p.begins_with("@") else n.get_parent().get_class())
		else:
			continue
		totals[key] = int(totals.get(key, 0)) + tri
		counts[key] = int(counts.get(key, 0)) + 1
	var keys := totals.keys()
	keys.sort_custom(func(a: String, b: String) -> bool: return int(totals[a]) > int(totals[b]))
	var sum := 0
	for k: String in keys:
		sum += int(totals[k])
	print("PROBE total %dk triangles in the scene (before culling and shadows)" % (sum / 1000))
	for k in mini(18, keys.size()):
		print("PROBE %7dk  x%-4d %s" % [int(totals[keys[k]]) / 1000, int(counts[keys[k]]), keys[k]])
	get_tree().quit()
