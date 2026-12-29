extends CharacterBody3D

const Command = preload("res://logic/controls.gd")
const Footsteps = preload("res://logic/footsteps.gd")
const Station = preload("res://logic/station.gd")
const Sound = preload("res://logic/sound.gd")
var hp: int
var armor: int
var cells: int
var shells: int
var shotgun: bool
var weapon: int
var cooldown: int
var yaw: float
var pitch: float
var bob: float
var gait: float
var sway: float
var recoil: float
var muzzle: float
var mark: float
var hurt: float
var hit_side: float
var swap: float
var steps := Footsteps.new()
@onready var camera: Camera3D = $Camera
@onready var light: OmniLight3D = $Camera/MuzzleLight

func reset(spawn: Vector3) -> void:
	position = spawn
	velocity = Vector3.ZERO
	hp = 100
	armor = 0
	cells = 64
	shells = 0
	shotgun = false
	weapon = 1
	cooldown = 0
	yaw = 0
	pitch = 0
	bob = 0
	gait = 0
	sway = 0
	recoil = 0
	muzzle = 0
	mark = 0
	hurt = 0
	hit_side = 0
	swap = 0
	steps.reset()
	update_camera()

func eye() -> Vector3:
	return position + Vector3.UP * 0.61

func facing() -> Vector3:
	return Vector3(cos(yaw), 0, sin(yaw))

func ammo() -> int:
	return cells if weapon == 1 else shells

func select(which: int, sound: Sound) -> void:
	if which == -1:
		which = 3 - weapon
	if which == weapon or (which == 2 and not shotgun) or which == 0:
		return
	weapon = which
	swap = 1.0
	cooldown = maxi(cooldown, 14)
	sound.play("switch")

func tick(cmd: Command, station: Station, sound: Sound) -> void:
	yaw = wrapf(yaw + cmd.look.x, -PI, PI)
	pitch = clampf(pitch + cmd.look.y, -0.33, 0.33)
	sway = lerpf(sway, clampf(cmd.look.x * 175.0 + cmd.move.y * 3.0, -11.0, 11.0), 0.28)
	var face := facing()
	var input := cmd.move.limit_length()
	var speed := 5.2 if cmd.sprint else 3.45
	var zone := station.room_at(position)
	var wet := zone != null and zone.deck == "water"
	if wet:
		speed *= 0.76
	var target := (face * input.x + Vector3(-face.z, 0, face.x) * input.y) * speed
	velocity = velocity.lerp(target, 0.31)
	var before := position
	move_and_slide()
	velocity.y = 0
	# Keep the collision cylinder above climbable risers, smooth the eye height.
	position.y = move_toward(before.y, station.ground(position), 0.034)
	var dist := Vector2(position.x - before.x, position.z - before.z).length()
	steps.sample(get_physics_process_delta_time(), position, velocity, true, false, sound, false, wet)
	finish_motion(cmd, sound, dist)

func finish_motion(cmd: Command, sound: Sound, dist: float) -> void:
	bob += dist * 3.85
	gait = lerpf(gait, minf(1, dist * 21.0), 0.18)
	cooldown = maxi(0, cooldown - 1)
	muzzle = maxf(0, muzzle - 0.23)
	mark = maxf(0, mark - 0.083)
	recoil *= 0.82
	hurt *= 0.92
	swap = maxf(0, swap - 0.076)
	select(cmd.switch_to, sound)

func update_camera() -> void:
	camera.position = Vector3(0, 0.61 + sin(bob * 2.0) * gait * 0.022, 0)
	camera.rotation = Vector3(pitch + recoil * 0.012, -PI / 2.0 - yaw, 0.0)
	light.visible = muzzle > 0.01
	light.light_energy = muzzle * (2.1 if weapon == 2 else 1.4)

func damage(amount: int, origin: Vector3) -> void:
	var absorbed := mini(armor, floori(amount * 2.0 / 3.0))
	armor -= absorbed
	hp = maxi(0, hp - amount + absorbed)
	hurt = minf(1, hurt + 0.58)
	var front := facing()
	hit_side = Vector3(-front.z, 0, front.x).dot((origin - position).normalized())
