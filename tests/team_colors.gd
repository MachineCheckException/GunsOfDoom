extends SceneTree
## Exercise a complete roster without a network or input device.
const Rival = preload("res://logic/rival.gd")
const Hands = preload("res://logic/view_weapon.gd")
const Wire = preload("res://logic/net_wire.gd")
var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL team colours: ", message)
		failed = true

func _state(slot: int) -> Dictionary:
	return {"slot": slot, "team": Wire.side(slot), "bot": slot != 1,
		"life": 1, "hp": 100, "weapon": 1 + slot % 2, "crouched": false,
		"position": Vector3(slot % 10 - 5, 0, -6), "velocity": Vector3.ZERO,
		"yaw": PI / 2, "pitch": 0.0, "grounded": true}

func _run() -> void:
	var camera := Camera3D.new()
	camera.position.y = 1.6
	root.add_child(camera)
	var peers: Array[Rival] = []
	for slot in range(1, Wire.TEAM_SLOTS):
		var peer := Rival.new()
		root.add_child(peer)
		peers.append(peer)
		var state := _state(slot)
		peer.sync(state, 0)
		var suit := "Ember" if slot < Wire.TEAM_SIZE else "Tide"
		_check(peer.has_node(suit), "wrong helmet for slot %d" % slot)
		_check(peer._paint.get_shader_parameter("team") == state.team, "armour palette")
		_check(peer.has_node("Ally") == (slot < Wire.TEAM_SIZE), "only teammates marked")
		_check(peer.muzzle_position().distance_to(peer.position) > 0.8, "weapon attached")
	var ally := peers[0]
	var mark := ally.get_node("Ally") as Sprite3D
	_check(not mark.no_depth_test and mark.position.y > 1.85, "marker depth and height")
	_check(mark.texture != peers[1]._marker.texture, "humans and bots distinct")
	var remote := _state(1)
	remote.life = 2
	remote.position = Vector3(0, 0, -31)
	ally.sync(remote, 0)
	var model := ally._unit
	var base := mark.scale.x
	camera.fov = rad_to_deg(2.0 * atan(Rival.Runner.HIP_TAN / 3.2))
	ally._update_detail()
	ally._pose(Vector3.ZERO, 0.0, 0.0, 0.016)
	_check(ally._compact and ally._unit == model and ally._in_view, "scoping preserves the distant rig")
	_check(is_equal_approx(mark.scale.x * 3.2, base), "ally chevron keeps its screen size")
	camera.rotation.y = PI / 3
	ally._update_detail()
	_check(not ally._in_view, "off-axis pose updates can sleep behind the scope mask")
	camera.rotation.y = 0
	camera.fov = Rival.Runner.HIP_FOV
	var state := _state(1)
	state.bot = true
	ally.sync(state, 0)
	_check(mark.texture == peers[1]._marker.texture, "bot replaces human in same slot")
	ally.sync(state, 1)
	_check(not mark.visible, "local team changed")
	state.hp = 0
	ally.sync(state, 0)
	_check(not mark.visible, "death")
	state.life += 1
	state.hp = 100
	state.crouched = true
	ally.sync(state, 0)
	_check(mark.visible and mark.position.y < 1.6, "crouched respawn")
	ally.clear()
	_check(not mark.visible and not ally.is_processing(), "despawn")
	state.erase("team")
	state.erase("bot")
	ally.sync(state)
	_check(not mark.visible and ally.team == -1 and ally.has_node("Ember"), "duel slot 1")
	state.slot = 0
	ally.sync(state)
	_check(ally.has_node("Tide") and ally._paint.get_shader_parameter("team") == -1, "duel slot 0")
	ally.sync(_state(0), 0)
	_check(ally.has_node("Ember") and mark.visible, "same slot switched to teams")
	peers[-1].sync(_state(Wire.TEAM_SLOTS - 1), 1)
	_check(peers[-1]._marker.visible and peers[-1]._marker.texture != mark.texture, "yellow ally")
	var hands := Hands.new()
	camera.add_child(hands)
	var runner := {"weapon": 1, "swap": 0.0, "bob": 0.0, "gait": 0.0, "sway": 0.0,
		"recoil": 0.0, "velocity": Vector3.ZERO, "muzzle": 0.0}
	for side in [0, 1]:
		hands.pose(runner, 0.0, 1, side)
		_check(hands._fabric.get_shader_parameter("team") == side, "glove palette")
	hands.pose(runner, 0.0, 1)
	_check(hands._fabric.get_shader_parameter("team") == -1, "duel gloves")
	await process_frame
	if not failed:
		print("PASS: 59 remote operators, team markers, bot replacement, respawn, duel and gloves")
	quit(1 if failed else 0)
