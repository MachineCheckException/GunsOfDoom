extends "res://server/rooms/meetings.gd"
## Real applications use the same snapshots, TAKE and movement packets.
## No test commands are sent to the running match.
const Zone = preload("res://logic/royale_zone.gd")
const Pilot = preload("res://logic/arena_bot.gd")

class Explorer extends Seat:
	var items := {}
	var requested := 0
	var confirmed := 0
	var observer_frames := 0
	var planner := Pilot.new()
	var visited := 0
	var stages := 0
	var grabbed := false

	func _ready() -> void:
		super._ready()
		ground_list.connect(func(rows): items = rows)
		equipped.connect(func(which): confirmed = which)

	func _route() -> void:
		_ray.collision_mask = Layout.mask(Layout.FULL)
		_path.clear()

	func reset_match() -> void:
		super.reset_match()
		grabbed = false
		items.clear()
		requested = 0
		visited = 0
		stages = 0
		confirmed = 0
		observer_frames = 0

	func _sample(rows: Array) -> void:
		super._sample(rows)
		if not last.is_empty():
			reconcile_gear(body, last)
			if confirmed and body.has_weapon(confirmed):
				body.select(confirmed, null)
		if not last.is_empty() and last.hp == 0 and room_state.get("objective", {}).get("out", 0) & (1 << _slot):
			if rows.any(func(row): return row.hp > 0):
				observer_frames += 1

	func pick(cmd: Command) -> void:
		var closest := 4.0
		var item := {}
		for row: Dictionary in items.values():
			var d := body.position.distance_to(row.at)
			if d < closest:
				item = row
				closest = d
		if not item:
			return
		var diff: Vector3 = item.at - body.position
		body.yaw = atan2(diff.z, diff.x)
		if closest >= 1.02:
			cmd.move.x = 1
		elif requested < _server_tick:
			take_from_ground(item.id, 0)
			requested = _server_tick + 14

	func head_for(center: Vector3, stage: int, cmd: Command) -> void:
		if visited != stage:
			visited = stage
			_path.clear()
			var space := layout.get_world_3d().direct_space_state
			var origin := planner._anchor(space, body.position)
			var goal := planner._anchor(space, center)
			for p: Vector3 in planner._lanes.get_point_path(origin, goal):
				_path.append(Vector2(p.x, p.z))
		var here := Vector2(body.position.x, body.position.z)
		while not _path.is_empty() and _path[0].distance_to(here) < .24:
			_path.remove_at(0)
		if not _path.is_empty():
			var diff := _path[0] - here
			body.yaw = diff.angle()
			cmd.move.x = minf(1, diff.length() * 1.2)
			cmd.sprint = diff.length() > 1.6

	func drive(rally: bool, battle: bool) -> void:
		if phase() != Rules.LIVE or not _member or last.is_empty() or not room_state.has("objective"):
			return
		var state: Dictionary = room_state.objective
		stages |= 1 << (state.stage - 1)
		if not last.hp:
			return
		body.position = last.position
		body.pitch = 0.0
		var cmd := Command.new()
		if not grabbed and confirmed and last.weapon == confirmed:
			grabbed = true
		if not grabbed:
			pick(cmd)
		elif rally and (battle or number < 3):
			var enemy := _visible() if battle else {}
			if enemy.is_empty():
				head_for(state.marks[1], state.stage, cmd)
			else:
				_engage(cmd, enemy)
			cmd.reload = last.ammo == 0 and not last.reload_ticks
		submit(cmd, body)

var rally := false
var battle := false
var preparing := true

func _initialize() -> void:
	scenario = "royale"
	var http := OS.get_environment("DUSK_TEST_HTTP_PORT").to_int()
	if http < 1024:
		printerr("FAIL use python3 server/rooms/test_royale.py")
		quit(1)
		return
	api = "http://127.0.0.1:%d" % http
	var map := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = preload("res://art/dust_ii/collision.res")
	map.add_child(shape)
	root.add_child(map)
	root.add_child(layout)
	root.add_child(directory)
	directory.allocated.connect(_allocated)
	directory.refused.connect(func(reason): _check(false, "directory " + reason))
	_run.call_deferred()

func _physics_process(_delta: float) -> bool:
	if not preparing:
		for c in seats:
			c.drive(rally, battle)
	return false

func _play(count: int) -> void:
	var host := _host()
	var settings := Rules.preset(Rules.ROYALE)
	settings.size = count
	_check(host.room_action("config", settings), "choose rules")
	await _until(func(): return seats.all(func(c): return c.room_state.rules == settings), "vote size")
	for seat in seats:
		seat.reset_match()
		if seat != host:
			_check(seat.room_action("ready", {"ready": true}), "ready")
	await _until(func(): return host.room_state.can_start, "host enabled")
	_check(host.room_action("start"), "launch")
	preparing = false
	await _until(func(): return seats.all(func(c):
		return c.phase() == Rules.LIVE and c.frames >= 7 and c.grabbed), "gear")
	if failed:
		return
	for seat in seats:
		_check(seat._team == -1 and seat.room_state.players.size() == count, "roster")
		_check(seat.acknowledged and seat.distance > 1.0, "movement to gear")
	print("ROYALE GEAR clients=",seats.size()," seats=", count)
	if not battle:
		await _until(_settled, "settled after pickup")
		await _disconnect(0, 1)
		if failed:
			return
	rally = true
	await _until(func(): return seats.all(func(c): return c.phase() == Rules.RESULTS), "end", 140)
	rally = false
	preparing = true
	if failed:
		return
	var final := host.room_state
	var watched := 0
	for seat in seats:
		var copy := seat.room_state
		_check(copy.winner == final.winner and copy.objective == final.objective, "same result")
		_check(copy.players.all(func(row): return row.deaths <= 1), "single life")
		if seat.observer_frames >= 35:
			watched += 1
		if not battle:
			_check(seat.stages == 7, "all three circles")
	var total := 0
	for row in final.players:
		total += row.kills
	if battle:
		_check(total > 0, "round with combat")
	else:
		_check(watched > 0 and not total, "observing storm casualties")
	print("ROYALE RESULT clients=",seats.size()," seats=",count," observed=",watched,
			" stage=",final.objective.stage," kills=",total," winner=",final.winner)

func _run() -> void:
	for i in 6:
		await _add(Explorer.new())
		if failed:
			return
	await _play(6)
	if failed:
		return
	_check(_host().room_action("lobby"), "return")
	await _until(func(): return seats.all(func(c): return c.phase() == Rules.LOBBY), "lobby")
	for i in 4:
		var departing: Seat = seats.pop_back()
		departing.leave()
	await _until(func(): return seats.all(func(c): return c.room_state.players.size() == 2), "two left")
	battle = true
	await _play(12)
	if failed:
		return
	for seat in seats:
		seat.leave()
	for i in 42:
		await physics_frame
	print("ROYALE PASS rounds=2 clients=6 resume=1 checks=", checks)
	quit(0)
