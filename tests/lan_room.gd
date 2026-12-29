extends SceneTree
## Exercise the same home -> modes -> side path as the phone. Send Dusk
## discovery only over loopback on a dedicated test port, never on a live LAN.
const Room = preload("res://logic/lan_room.gd")
const Server = preload("res://logic/arena_server.gd")
const Run = preload("res://logic/dust_run.gd")
const ADDRESS := "127.0.0.1"
const PORT := 31962
const DISCOVERY := 31963
const Scene := preload("res://scenes/dust_run.tscn")
var failed := false
var locations := []
var client: Run

func _initialize() -> void:
	if DisplayServer.get_name() != "headless":
		printerr("FAIL LAN test runs headless only")
		quit(1)
		return
	_start.call_deferred()

func _check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		printerr("FAIL Dusk LAN: ", why)

func _tap(at: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.position = at
	for down in [true, false]:
		event.pressed = down
		client._input(event)

func _start() -> void:
	var host := Server.new()
	var space := SubViewport.new()
	space.own_world_3d = true
	space.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(space)
	space.add_child(host)
	var lobby := Room.new()
	space.add_child(lobby)
	_check(host.listen(ADDRESS, PORT) == OK, "match bind")
	_check(lobby.advertise(PORT, ADDRESS, DISCOVERY) == OK, "announcement bind")
	if failed:
		quit(1)
		return
	client = Scene.instantiate()
	root.add_child(client)
	client.server_address = ADDRESS
	client.server_port = PORT + 2
	client._lobby.destination = ADDRESS
	client._lobby.destination_port = DISCOVERY
	client._lobby.found.connect(func(ip, port): locations.append([ip, port]))
	await physics_frame
	_check(client.mode == Run.Mode.TITLE and not client._lobby.is_processing(), "idle before Play")
	_tap(client.front.button("play").get_center())
	_tap(client.front.button("teams").get_center())
	_check(client.mode == Run.Mode.NETWORK and not client.connecting and not client._lobby.is_processing(), "must pick a side")
	var center := (client.duel.size * 0.5).round()
	_tap(center + client.duel.RED.get_center())
	_check(client.duel.message == client.duel.SEARCHING and client._lobby.is_processing(), "finding a room")
	client.navigate_back()
	for i in 55:
		await physics_frame
	_check(locations.is_empty() and not client.online and host.teams.humans == 0 and client.front.modes, "back cancels the search")
	_tap(client.front.button("teams").get_center())
	_tap(center + client.duel.YELLOW.get_center())
	for i in 180:
		await physics_frame
		if client.online:
			break
	_check(locations == [[ADDRESS, PORT]] and not client._lobby.is_processing(), "real UDP response instead of stale address")
	_check(client.online and client.team_mode and client.local_team == 1 and client.mode == Run.Mode.PLAY, "yellow team joined")
	_check(client.peers.size() == 60 and host.teams.humans == 1 and client.runner.weapon == Run.Ballistics.PISTOL, "full roster and sidearm")
	if client.online:
		client.change_mode(Run.Mode.PAUSE)
		client.open_settings()
		var clock := client.ticks
		for i in 6:
			await physics_frame
		_check(client.ticks > clock and client.online, "server match stays live in settings")
		client.edit_controls()
		for i in 6:
			await physics_frame
		_check(client.mode == Run.Mode.HUD_EDIT and client.ticks > clock + 6, "still online during layout edit")
		client.navigate_back()
		client.return_to_title()
		for i in 10:
			await physics_frame
		_check(client.mode == Run.Mode.TITLE and host.teams.humans == 0 and not client.connecting, "leave to home")
	lobby.stop()
	locations.clear()
	client._lobby.locate(ADDRESS, PORT + 2)
	for i in 65:
		await physics_frame
	_check(locations == [[ADDRESS, PORT + 2]] and not client._lobby.is_processing(), "fallback on private networks blocking discovery")
	if not failed:
		print("PASS: LAN discovery, cancel, 30v30 auto-join by side, live HUD editor, leave and fallback")
	quit(1 if failed else 0)
