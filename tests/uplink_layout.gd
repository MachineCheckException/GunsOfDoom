extends SceneTree
## Inspect the static plan independently of the play-through. Removing one
## gate from the walkable graph must actually isolate its protected room.
const Station = preload("res://logic/station.gd")
const MAP = preload("res://scenes/uplink.tscn")
var base: Station
var failures := 0

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		if failures < 12:
			printerr("FAIL Uplink layout ", label)

func _cell(at: Vector3) -> Vector2i:
	return Vector2i(floori(at.x), floori(at.z))

func _reached(keys: Array) -> Dictionary:
	var origin := _cell(base.get_node("Start").position)
	var queue: Array[Vector2i] = [origin]
	var visited := {origin: true}
	var i := 0
	while i < queue.size():
		var p := queue[i]
		i += 1
		var zone := base.rooms[p]
		for off: Vector2i in Station.SIDES:
			var spot := p + off
			if visited.has(spot) or not base.rooms.has(spot):
				continue
			var next := base.rooms[spot]
			if next.gate and next.gate not in keys:
				continue
			if absf(zone.position.y - next.position.y) > .3:
				continue
			visited[spot] = true
			queue.append(spot)
	return visited

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	base = MAP.instantiate()
	root.add_child(base)
	await physics_frame
	var fuse := _cell(base.get_node("Actors/Fuse").position)
	var closet := _cell(base.get_node("Actors/Shield").position)
	var core := _cell(base.get_node("Terminal").position)
	var panel := core + Vector2i.DOWN
	var extraction := _cell(base.get_node("Pad").position)
	var chief := _cell(base.get_node("Actors/Warden").position)
	var enemies := 0
	var all := _reached([1,2,3,4])
	_check(base.gates.size() == 4 and base.paints.has("core") and base.paints.has("water"), "materials")
	_check(not base.rooms.has(core) and all.has(panel), "console")
	_check(all.size() == base.rooms.size(), "inaccessible pocket")
	for actor in base.get_node("Actors").get_children():
		_check(all.has(_cell(actor.home)), actor.name)
		_check(absf(base.ground(actor.home) - actor.home.y) < .02, "height " + actor.name)
		if actor.enemy:
			enemies += 1
	for gate in base.gates:
		var tags := [1,2,3,4]
		tags.erase(gate.tag)
		var visited := _reached(tags)
		match gate.tag:
			1: _check(not visited.has(fuse) and visited.has(panel), "pump room bypass")
			2: _check(not visited.has(panel) and visited.has(fuse), "interlock bypass")
			3: _check(not visited.has(chief) and not visited.has(extraction) and visited.has(panel), "array bypass")
			4: _check(not visited.has(closet) and visited.has(fuse) and visited.has(extraction), "secret bypass")
		var normal := Vector3.RIGHT if gate.tag != 1 else Vector3.FORWARD
		var eye := gate.position + Vector3.UP * .61
		var ray := PhysicsRayQueryParameters3D.create(eye - normal, eye + normal, 1)
		var hit := base.get_world_3d().direct_space_state.intersect_ray(ray)
		_check(hit.get("collider") == gate and not gate.raised, "open gap " + gate.name)
	_check(enemies == 13 and base.get_node("Actors/Warden").kind == "walker", "roster")
	_check(all.has(Vector2i(38,10)) and all.has(Vector2i(38,23)), "ring roads")
	print("FAIL " if failures else "PASS ", "Uplink layout rooms=", base.rooms.size(),
			" doors=",base.gates.size()," enemies=",enemies," errors=",failures)
	quit(1 if failures else 0)
