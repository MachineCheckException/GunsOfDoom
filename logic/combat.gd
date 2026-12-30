extends Node3D

const Actor = preload("res://logic/actor.gd")
const Ballistics = preload("res://logic/ballistics.gd")
const Player = preload("res://logic/player.gd")
const Sound = preload("res://logic/sound.gd")
const Sparks = preload("res://logic/sparks.gd")
const PLASMA := preload("res://scenes/bolt.tscn")
const MISSION_REACH := 36.0

class Bolt:
	var body: Node3D
	var velocity: Vector3
	var damage: int
	var time := 4.0

@onready var sparks: Sparks = $Sparks
@onready var game = get_parent()
@onready var player: Player = $"../Player"
@onready var sound: Sound = $"../Sound"
var bolts: Array[Bolt] = []
var kills := 0
var hits := 0
var shots := 0
@export var practice := false

func reset() -> void:
	kills = 0
	hits = 0
	shots = 0
	for bolt in bolts:
		bolt.body.queue_free()
	bolts.clear()
	sparks.reset()

func shoot() -> void:
	var heavy := player.weapon == 2
	if practice and not game.runner.can_fire():
		return
	if player.ammo() == 0:
		sound.play("empty")
		player.cooldown = 16
		if heavy and player.cells > 0:
			player.select(1, sound)
		elif not heavy and player.shotgun and player.shells > 0:
			player.select(2, sound)
		else:
			game.toast("ПАТРОНЫ КОНЧИЛИСЬ  /  НАЙДИ ПРИПАСЫ", 45)
		return
	shots += 1
	player.muzzle = 1.0
	player.recoil = Ballistics.recoil_strength(player.weapon)
	if practice:
		sound.gun(player.weapon)
		game.discharge()
		return
	player.cooldown = Ballistics.cooldown_ticks(player.weapon)
	if heavy:
		player.shells -= 1
		sound.play("burst")
	else:
		player.cells -= 1
		sound.play("pulse")
	# The original mission uses a horizontal fan and no distance falloff.
	var count := Ballistics.projectile_count(player.weapon)
	var power := Ballistics.base_damage(player.weapon)
	var middle := (count - 1) * 0.5
	var spread := 0.008 if heavy else 0.015
	var eye := player.eye()
	var slope := tan(player.pitch)
	var connected := false
	for i in count:
		var angle := player.yaw
		if heavy:
			angle += (i - middle) * 0.024 + game.rng.randf_range(-0.005, 0.005)
		var direction := Vector3(cos(angle), 0, sin(angle))
		var victim := _target(direction, spread, eye, slope)
		if victim:
			connected = true
			hit(victim, power)
		else:
			var end := eye + (direction + Vector3.UP * slope) * MISSION_REACH
			var impact: Dictionary = game.trace(eye, end)
			if not impact.is_empty():
				sparks.spray(impact.position + impact.normal * 0.02, 4, Color("ffa437"), 0.6)
	if connected:
		hits += 1
		player.mark = 1.0
		sound.play("hit")

func _target(direction: Vector3, spread: float, eye: Vector3, slope: float) -> Actor:
	# A little vertical assistance keeps keyboard-only play viable across the steps.
	var best := MISSION_REACH
	var victim: Actor
	var right := Vector3(-direction.z, 0, direction.x)
	for actor: Actor in game.actors:
		if actor.hp <= 0:
			continue
		var center := actor.center()
		var rel := center - eye
		var depth := rel.dot(direction)
		if depth <= 0.0 or depth >= best:
			continue
		if absf(rel.dot(right)) > actor.radius + depth * spread:
			continue
		if absf(rel.y - slope * depth) > actor.height * 0.55 + 0.22 + depth * 0.054:
			continue
		if game.sight(eye, center):
			best = depth
			victim = actor
	return victim

func hit(actor: Actor, amount: int) -> void:
	if actor.hp <= 0:
		return
	actor.hp -= amount
	actor.awake = true
	actor.flash = 1.0
	var p := actor.center()
	sparks.spray(p, 5, Color("ff882c"))
	if actor.hp > 0:
		return
	var explosive := actor.kind == "barrel"
	if not explosive:
		kills += 1
	actor.destroy()
	if actor.is_warden:
		game.toast("СТРАЖ УНИЧТОЖЕН  /  ИДИ К ВЫХОДУ", 165)
	sparks.spray(p, 52 if explosive else 26, Color("ff5418"), 1.35)
	sound.play_at("blast", p)
	if explosive:
		var near := flat_distance(player.position, p)
		if near < 2.8 and game.sight(p, player.eye()):
			game.hurt(int(54.0 - 18.0 * near), p)
		for other: Actor in game.actors:
			if other.hp <= 0:
				continue
			var d := flat_distance(other.position, p)
			if d < 3.6 and game.sight(p, other.center()):
				hit(other, int(145.0 - d * 37.0))

func launch(actor: Actor) -> void:
	var heavy := actor.kind == "walker"
	var from := actor.center()
	var target := player.position + Vector3.UP * 0.5 + player.velocity * (0.18 if heavy else 0.06)
	var travel := maxf(0.10, flat_distance(from, target) / (5.5 if heavy else 6.4))
	var velocity := (target - from) / travel
	var lanes := 1 if actor.is_warden else 0
	for lane in range(-lanes, lanes + 1):
		var bolt := Bolt.new()
		bolt.body = PLASMA.instantiate()
		bolt.body.position = from
		bolt.velocity = velocity.rotated(Vector3.UP, 0.17 * lane)
		bolt.damage = 13 if actor.is_warden else (17 if heavy else 9)
		add_child(bolt.body)
		bolts.append(bolt)
	sound.play_at("bolt", from)
	sparks.spray(from, 8, Color("ff5322"), 0.45)

func tick(delta: float) -> void:
	for i in range(bolts.size() - 1, -1, -1):
		var bolt := bolts[i]
		var p := bolt.body.position
		var next := p + bolt.velocity * delta
		bolt.time -= delta
		if not game.sight(p, next):
			bolt.time = 0
			sparks.spray(p, 8, Color("ff942c"))
		elif flat_distance(next, player.position) < 0.26 and absf(next.y - player.position.y - 0.49) < 0.49:
			bolt.time = 0
			game.hurt(bolt.damage, p)
		if bolt.time <= 0:
			bolt.body.queue_free()
			bolts.remove_at(i)
		else:
			bolt.body.position = next
			if game.ticks % 2 == 0:
				sparks.spray(p, 1, Color("ff5122"), 0.1)
	sparks.tick(delta)

static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
