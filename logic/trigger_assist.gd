extends RefCounted
## Optional practice trigger. It only presses fire after a continuous hold
## on a visible target. No camera movement, lead or selection through cover.
const Guns = preload("res://logic/ballistics.gd")
const Runner = preload("res://logic/runner.gd")
const Zones = preload("res://logic/hit_zones.gd")
const Rules = preload("res://logic/party_rules.gd")
const HOLD := 13
var obscured := Callable()
var _slot := -1
var _weapon := 0
var _time := 0

func reset() -> void:
	_slot = -1
	_weapon = 0
	_time = 0

static func permits(bot: bool, range_active: bool, friends: bool, state: Dictionary) -> bool:
	return bot or range_active or (friends and state.get("phase") == Rules.LIVE and state.rules.get("auto_fire", false))

func _target(run, cmd) -> int:
	var body: Runner = run.runner
	var at := body.shot_origin()
	var offset := body.ballistics.aim()
	var yaw: float = body.yaw + cmd.look.x + offset.x
	var pitch: float = clampf(body.pitch + cmd.look.y + offset.y, -1.55, 1.55)
	var dir := Vector3(cos(yaw) * cos(pitch), sin(pitch), sin(yaw) * cos(pitch))
	var reach := Guns.shot_range(body.weapon)
	var wall: Dictionary = run.trace(at, at + dir * reach)
	if not wall.is_empty():
		reach = minf(reach, at.distance_to(wall.position))
	if run.range_session.active:
		var target: float = run.range_session.distance(at, dir, reach)
		if not run.range_session.playing or target >= reach:
			return -1
		return -1 if obscured.is_valid() and obscured.call(at,at+dir*target) else 60
	var found := -1
	for slot: int in run.avatars:
		var avatar = run.avatars[slot]
		if not avatar.alive or not avatar.visible or slot == run.local_slot:
			continue
		var p: Vector3 = avatar.global_position
		var height := Runner.CROUCHED if avatar.is_crouched() else Runner.STANDING
		var hit := Zones.intersect(at, dir, Vector4(p.x, p.y, p.z, height), avatar.peek_shift())
		if hit.x < 0 or hit.x >= reach:
			continue
		reach = hit.x
		var ally: bool = run.team_mode and avatar.team == run.local_team
		var forbidden: bool = run.friends and Rules.heads(run.arena.room_state.rules) and int(hit.y) != Zones.HEAD
		found = -1 if ally or forbidden else slot
	if found >= 0 and obscured.is_valid() and obscured.call(at, at + dir * reach):
		return -1
	return found

func apply(run, cmd) -> void:
	var setting: int = run.options.values.assist
	var body: Runner = run.runner
	if not setting or (setting == 1 and not cmd.aim) or cmd.reload or cmd.shoot or cmd.switch_to \
			or body.hp <= 0 or body.mantle.remaining or body.reload_ticks or body.weapon in [Guns.BLADE, Guns.HAMMER] \
			or run.connecting or not permits(run.bot_mode, run.range_session.active, run.friends, run.arena.room_state):
		reset()
		return
	var current := _target(run, cmd)
	if current < 0 or current != _slot or body.weapon != _weapon:
		reset()
	if current >= 0:
		_weapon = body.weapon
		_slot = current
		_time = mini(HOLD, _time + 1)
		cmd.shoot = _time >= HOLD and not body.trigger_locked
