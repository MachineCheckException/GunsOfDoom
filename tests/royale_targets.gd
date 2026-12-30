extends "res://tests/objective_targets.gd"
## Exercise the real Full map, touch action, weapon supply and both map crops.
const Zone = preload("res://logic/royale_map.gd")
const Supplies = preload("res://logic/floor_gear.gd")
const Guns = Supplies.Guns
const START := 400

func _capture(label: String) -> void:
	if captures.is_empty():
		return
	await process_frame
	RenderingServer.force_draw(false)
	var frame := root.get_texture().get_image()
	_check(frame.save_png(captures.path_join(label + ".png")) == OK, "photo")

func _here(at: Vector3, yaw: float, pitch := -.12) -> void:
	run.runner.position = at
	run.runner.yaw = yaw
	run.runner.pitch = pitch
	run._refresh_camera()

func _sync() -> void:
	run.callouts.mini.update_plan()
	run.objective_models.sync(run)
	run._nearby()
	run.hud._sync_state(true)
	run.hud.queue_redraw()
	run.touch.queue_redraw()

func _now(route: int, index: int, sec: int) -> void:
	var room := run.arena.room_state
	var obj := Zone.plan(route, index, START)
	room.seconds = 120 - sec
	room.red = room.rules.size - 3 * index
	obj.title = "Зона %d/3" % (index + 1)
	obj.points = {0: room.rules.size}
	run.arena._server_tick = START + sec * Zone.HZ
	_status(Rules.ROYALE, obj)
	_sync()

func _arcs() -> void:
	for box in [Rect2(128, 26, 224, 220), Rect2(1, 1, 50, 29)]:
		for at in [box.get_center(), box.end, box.position + Vector2(4, 3), box.get_center() + Vector2(45, -9)]:
			for r: float in [0, 1, 8, 32, 43, 95, 129.6]:
				var spans := Zone.arcs(box, at, r)
				if not r:
					_check(spans.is_empty(), "collapsed circle")
					continue
				for j in 64:
					var angle := TAU * (float(j) + .11) / 64.0
					var inside := false
					for span in spans:
						inside = inside or (angle >= span.x and angle <= span.y)
					_check(inside == box.has_point(at + Vector2.from_angle(angle) * r), "clipping")

func _exercise() -> void:
	_arcs()
	run.set_physics_process(false)
	run.get_node("DustII").show()
	run.layout.configure(Layout.FULL, false)
	run.runner.world_mask(Layout.mask(Layout.FULL))
	run.local_team = -1
	run.runner.equip_fixed(Guns.PISTOL)
	run.runner.equip_slots()
	var room := run.arena.room_state
	room.rules = Rules.preset(Rules.ROYALE)
	room.you = 1
	room.players[0].id = 1
	room.red = room.rules.size
	room.yellow = 0
	run.peers = [{"slot": 1, "position": Vector3.ZERO, "team": -1, "hp": 100, "bot": false, "kills": 0}]
	var pair: Array = Zone.LANDINGS[0]
	_here(pair[0], 0, -.45)
	await physics_frame
	var floor_gear := Supplies.new()
	floor_gear.enabled = true
	var id := floor_gear.place(1, 29, pair[1] + Vector3.UP * .13, START)
	run.ground_view.refresh(floor_gear.items)
	var marks := run.callouts
	var mini := marks.mini
	_now(2, 0, 1)
	_check(not run.shop_enabled() and not run.action.visible, "loot only, initially out of reach")
	_check(run.hud._status_lines()[0].begins_with("Подберите"), "pickup hint")
	_check(marks.targets.royale and marks.targets.rows.size() == 1, "one rally point")
	_check(marks.objectives().is_empty() and mini.frame.pins.size() == 1, "no raw circle pins")
	_check(mini.frame.rings.size() == 2 and mini.frame.rings[0].z > mini.frame.rings[1].z, "two rims")
	_check(marks.targets.rows[0].at == Zone.ROUTES[2][0], "public next centre")
	_check(not marks.receive(1, 0, Kind.ENEMY, Vector3.ZERO), "no opponent pings")
	var first := mini.frame.duplicate(true)
	run.peers[0].position = pair[1]
	_sync()
	_check(mini.frame == first, "opponent movement hidden")
	_here(pair[0], 0, -.24)
	await _capture("start")
	_here(pair[0], 0, -.45)
	await _capture("landing")
	_here(pair[0] + Vector3.RIGHT * 1.1, 0, -.65)
	_sync()
	_check(run.action.visible and run.action.kind == &"pickup" and run.action.item == id, "pickup control")
	await _capture("gun")
	run.runner.equip_fixed(1)
	run.runner.equip_slots()
	run.ground_view.clear()
	_here(pair[1], -1.12)
	_sync()
	_check(not run.action.visible and run.hud._status_lines()[0] == "До сужения 19 с", "post-pickup clock")
	run.change_mode(Run.Mode.MAP)
	_check(not marks.visible and not mini.visible, "map takes over")
	await _capture("first")
	run.change_mode(Run.Mode.PLAY)
	_here(Zone.LANDINGS[2][0], PI * .5)
	_now(2, 1, 62)
	var before: Vector3 = mini.frame.rings[0]
	_check(run.hud._status_lines()[0] == "Сужение · 13 с", "second contraction")
	_check(marks.targets.storm.center != Zone.ROUTES[2][0], "moving centre")
	run.arena._server_tick += Zone.HZ
	_sync()
	_check(before.z > mini.frame.rings[0].z and run.hud._status_lines()[0].ends_with("12 с"), "tick without status")
	run.change_mode(Run.Mode.MAP)
	await _capture("circle")
	run.change_mode(Run.Mode.PLAY)
	_now(2, 2, 109)
	_check(mini.frame.hint == "За зоной" and mini.frame.rings[1].z == 0, "last marker")
	_check(run.hud._status_lines()[0] == "За зоной · −16 HP/с", "outside damage")
	_check(run.objective_models._ring.visible, "visible storm")
	await _capture("edge")
	run.change_mode(Run.Mode.MAP)
	await _capture("final")
	run.change_mode(Run.Mode.PLAY)
	_here(Zone.ROUTES[2][2], -PI * .5)
	_now(2, 2, 114)
	_check(run.hud._status_lines()[0] == "Сужение · 1 с", "last centre")
	run.arena._server_tick += Zone.HZ
	_sync()
	_check(run.hud._status_lines()[0] == "За зоной · −25 HP/с" and not run.objective_models.visible, "collapse")
	_status(Rules.ROYALE, {"stage": 3, "marks": [Vector3.ZERO], "until": 9123})
	_sync()
	_check(not marks.targets.royale and mini.frame.pins.is_empty() and mini.frame.rings.is_empty(), "invalid preview")
	room.phase = Rules.RESULTS
	marks.sync()
	_sync()
	_check(not marks.targets.royale and not marks.visible and run.hud._zone_hint.is_empty(), "results clear HUD")
	_check(not run.objective_models.visible, "results clear wall")
	if not failed:
		print("PASS ROYALE TARGETS checks=", checks, " touch=", run.mobile)
