extends SceneTree
## No ENet or renderer. A real Runner, a solid wall and the normal 70 Hz pilot.
const Match = preload("res://logic/team_match.gd")
const Brain = Match.Brain
const Runner = Match.Runner
const InputFrame = Match.Command
const DT := 1.0 / Match.Wire.HZ
var room := Match.new()
var observer: Runner
var other: Runner
var pilot: Brain
var opposing: Match.Fighter
var allies: Array[Runner] = []
var enemies: Array[Runner] = []
var smoke := false
var failures := 0

func _box(position: Vector3, size: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	var block := StaticBody3D.new()
	block.position = position
	block.add_child(shape)
	root.add_child(block)

func _initialize() -> void:
	_box(Vector3(0, -0.5, 0), Vector3(80, 1, 80))
	_box(Vector3(5, 2, 4), Vector3(0.25, 4, 4))
	root.add_child(room)

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		if failures <= 12:
			printerr("FAIL bot senses ", why)

func _position(skill := 1) -> void:
	observer.reset(Vector3(0, 0.005, 0))
	observer.pitch = -0.051
	observer.run_tick(InputFrame.new(), DT, room._sound)
	other.reset(Vector3(10, 0.005, 0))
	pilot.reset(0, 0, skill)

func _think() -> bool:
	var cmd := pilot.decide(observer, enemies, allies, DT, room._commands[0])
	cmd.move = Vector2.ZERO # Keep the sight lines fixed across difficulty levels.
	cmd.jump = false
	observer.run_tick(cmd, DT, room._sound)
	return cmd.shoot

func _difficulty() -> void:
	_check(not room.configure_bots(0), "difficulty changed while live")
	_check(pilot._pilot.skill == 2, "match setting not applied")
	for skill in 3:
		var times: Array[int] = []
		for attempt in 20:
			_position(skill)
			pilot._pilot._rng.seed = 7991 + attempt
			for i in 75:
				if _think():
					times.append(i)
					break
			_check(observer.hp == 100 and observer.armor == 0 and observer.weapon == Runner.Ballistics.PISTOL,
					"skill modified player stats")
		var window: Vector2i = [Vector2i(42, 63), Vector2i(25, 38), Vector2i(14, 24)][skill]
		_check(times.size() == 20 and times.min() >= window.x and times.max() <= window.y,
				"reaction outside window %s" % [times])
		print("Skill ", skill, " first shot ticks ", times.min(), "..", times.max())

func _opaque(_start: Vector3, _end: Vector3) -> bool:
	return smoke

func _vision() -> void:
	for skill in 3:
		_position(skill)
		other.position = Vector3(1, 0, -10)
		pilot._scan_enemies(observer, enemies, allies)
		_check(not pilot._focus, "peripheral target outside FOV")
		other.position = Vector3(10, 0, 0)
		_think()
		_check(pilot._focus == other, "failed to acquire")
		other.position.x += 1.0
		_think()
		var memory := pilot._last_seen
		_check(memory == other.position, "last visible tick lost")
		other.position.z = 6.0
		_check(not _think() and not pilot._focus, "continued aim behind wall")
		other.position.z = 8.0
		for i in 65:
			_check(not _think() and pilot._last_seen == memory, "tracked actor behind wall")
		for i in 160:
			_check(not _think(), "shot at stale memory")
		_check(pilot._pursuit <= 0.0 and not pilot._last_seen.is_finite(), "memory did not expire")
	_position()
	other.position = Vector3(7, 0, -7.5)
	pilot._scan_enemies(observer, enemies, allies)
	_check(pilot._focus == other, "edge of hip camera")
	observer.aim_blend = 1.0
	pilot._scan_enemies(observer, enemies, allies)
	_check(not pilot._focus, "zoom did not narrow view")
	_position()
	room.set_smoke_test(_opaque)
	for i in 45:
		_think()
	smoke = true
	for i in 22:
		_check(not _think() and not pilot._focus, "target in smoke")
	smoke = false
	observer.yaw = 0.0
	observer.pitch = -0.051
	for i in 25:
		_check(not _think(), "no reaction after smoke")
	room.set_smoke_test(Callable())
	_check(pilot._focus == other, "did not reacquire after smoke")
	room._replace(opposing, 101)
	_check(not pilot._focus and not pilot._last_seen.is_finite(), "controller inherited old contact")

func _shots() -> void:
	_position()
	observer.yaw = PI
	other.cooldown = 4
	room._fire(opposing, [opposing])
	_check(not pilot._heard.is_finite(), "rejected shot made noise")
	other.cooldown = 0
	room._fire(opposing, [opposing])
	_check(pilot._heard_kind == &"pistol" and not pilot._focus, "confirmed gunshot")
	var alert := pilot._heard
	_check(alert.is_finite() and alert.distance_to(other.position) > 0.2, "pinpoint hearing")
	other.position.z += 8.0
	for i in 12:
		_check(not _think() and pilot._heard == alert, "sound followed source or allowed fire")
	pilot.reset(0)
	room.weapon_noise(0, Vector3.RIGHT, 1)
	room.weapon_noise(1, Vector3.RIGHT * 18, 12)
	_check(not pilot._heard.is_finite(), "heard friendly shot or distant WHISPER")
	room.weapon_noise(1, Vector3.RIGHT * 15, 12)
	_check(pilot._heard_kind == &"suppressed", "missed WHISPER within earshot")
	_check(pilot._glance and pilot._destination(observer, enemies) == pilot._lane[0],
			"abandoned route to chase a distant sound")
	var pointing := pilot.decide(observer, enemies, allies, DT, room._commands[0])
	_check(pointing.look.x != 0.0 and not pointing.move.is_zero_approx() and not pointing.shoot,
			"glance should turn while staying on route")
	pilot.reset(0)
	room.weapon_noise(1, Vector3(10, 1.5, 8), 12)
	_check(not pilot._heard.is_finite(), "wall did not attenuate")
	room.weapon_noise(1, Vector3(10, 1.5, 8), 15, &"impact")
	_check(pilot._heard_kind == &"explosion" and not pilot._focus, "covered explosion")
	pilot.reset(0)
	room.noise(-1, Vector3.FORWARD * 4, 10.0)
	_check(pilot._heard_kind == &"alarm" and not pilot._focus, "neutral alarm")

func _steps() -> void:
	_position()
	observer.yaw = PI
	other.reset(Vector3(3, 0.005, 0))
	var walk := InputFrame.new()
	walk.move.x = 1.0
	for i in 28:
		other.run_tick(walk, DT, room._sound)
	_check(pilot._heard_kind == &"step" and not pilot._focus, "actual runner footfall")
	pilot.reset(0)
	other.reset(Vector3(2, 0.005, 0))
	other.steps.set_silent(true)
	walk.crouch = true
	for i in 60:
		other.run_tick(walk, DT, room._sound)
	_check(other.position.x > 3.5 and not pilot._heard.is_finite(), "quiet walking")
	other.reset(Vector3(2, 0.005, 0))
	walk.move.x = 0.48
	for i in 100:
		other.run_tick(walk, DT, room._sound)
	_check(other.position.x > 3.4 and not pilot._heard.is_finite(), "analogue half-stick stealth")
	walk.move.x = -1.0
	for i in 42:
		other.run_tick(walk, DT, room._sound)
	_check(pilot._heard_kind == &"step", "full speed crouch stays audible")
	pilot.reset(0)
	for i in 70:
		other.steps.sample(DT * 2.0, Vector3(2 + i * 0.035, 0, 0), Vector3.RIGHT * 1.225,
				true, true, room._sound, true)
	_check(not pilot._heard.is_finite(), "remote crouch cadence")
	other.reset(Vector3(3, 1.9, 0))
	other.steps.set_silent(true)
	for i in 45:
		other.run_tick(InputFrame.new(), DT, room._sound)
	_check(pilot._heard_kind == &"land", "silent walk suppressed landing")
	pilot.reset(0)
	other.steps.reset()
	for i in 60:
		other.steps.sample(DT, Vector3(1 + i * 0.04, 0, 0), Vector3.RIGHT * 2.8,
				true, true, room._sound, false, false, true)
	_check(not pilot._heard.is_finite(), "per-sample silence")

func _physics_process(_delta: float) -> bool:
	if room.get_physics_process_delta_time() <= 0:
		return false
	_check(not room.configure_bots(3) and room.configure_bots(2), "skill validation")
	observer = room._create_fighter(-1, 0).body
	opposing = room._create_fighter(-31, Match.Wire.TEAM_SIZE)
	other = opposing.body
	pilot = room._brains[0]
	allies.append(observer)
	enemies.append(other)
	_difficulty()
	_vision()
	_shots()
	_steps()
	if not failures:
		print("PASS BOT SENSES reaction, FOV, cover, smoke, memory, shot and stride events, replacement")
	quit(1 if failures else 0)
	return false
