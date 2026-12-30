@tool
extends CharacterBody3D
## Enemy, prop or pickup. Position refers to the floor, including for hovering actors.

const WARDEN := preload("res://art/actors/warden.svg")
const WARDEN_HP := 320
const WINDUP := 40
@export var is_warden := false

const ART := {
	"drone": preload("res://art/actors/drone.png"),
	"walker": preload("res://art/actors/walker.png"),
	"barrel": preload("res://art/actors/barrel.png"),
	"cells": preload("res://art/actors/cells.png"),
	"medkit": preload("res://art/actors/medkit.png"),
	"shells": preload("res://art/actors/shells.png"),
	"scatter": preload("res://art/actors/scatter.png"),
	"shield": preload("res://art/actors/shield.png"),
	"fuse": preload("res://art/actors/fuse.png"),
	"beacon": preload("res://art/actors/beacon.png"),
	"post": preload("res://art/actors/post.png"),
	"debris": preload("res://art/actors/debris.png"),
}
const HEIGHT := {
	"drone": 0.58, "walker": 1.06, "barrel": 0.72, "fuse": 0.61, "scatter": 0.49,
	"beacon": 1.34, "post": 1.45, "debris": 0.24,
}
const RADIUS := {"drone": 0.295, "walker": 0.33, "barrel": 0.24}
const HEALTH := {"drone": 42, "walker": 95, "barrel": 18}

@export_enum("drone", "walker", "barrel", "cells", "medkit", "shells", "scatter", "shield", "fuse", "beacon", "post") var kind := "drone":
	set(value):
		kind = value
		if is_node_ready() and Engine.is_editor_hint():
			configure()

@onready var sprite: Sprite3D = $Art
@onready var glow: Sprite3D = $Glow
@onready var shadow: Sprite3D = $Shadow
var home: Vector3
var radius: float
var height: float
var hp: int
var awake := false
var enemy: bool
var collectible: bool
var phase: float
var charge := 0
var delay := 0
var flash := 0.0
var brightness := 1.0

func _ready() -> void:
	home = position
	configure()

func configure() -> void:
	enemy = kind in ["walker", "drone"]
	collectible = kind in ["cells", "medkit", "shells", "scatter", "fuse", "shield"]
	hp = HEALTH.get(kind, 0)
	radius = RADIUS.get(kind, 0.19)
	height = HEIGHT.get(kind, 0.39)
	if is_warden:
		hp = WARDEN_HP
		height = 1.41
		radius = 0.41
	var width := height
	if kind in ["drone", "cells", "medkit", "shells", "scatter"]:
		width *= 1.4
	if kind == "barrel":
		width *= 0.9
	sprite.texture = WARDEN if is_warden else ART[kind]
	sprite.pixel_size = height / 80.0
	sprite.scale = Vector3(width / height, 1, 1)
	sprite.position.y = height * 0.5
	if kind == "drone":
		sprite.position.y += 0.39
	elif kind == "fuse":
		sprite.position.y += 0.21
	shadow.pixel_size = radius * 2.8 / 64.0
	glow.visible = kind in ["beacon", "fuse", "post"]
	glow.position.y = sprite.position.y + (height * 0.25 if kind == "beacon" else 0.0)
	glow.modulate = Color("ff852dbc") if kind == "beacon" else Color("58f3e5a0")
	glow.pixel_size = (1.45 if kind == "fuse" else 0.91) / 64.0
	collision_layer = 2 if hp > 0 else 0
	collision_mask = 7 if hp > 0 else 0
	if hp > 0:
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = 0.91 if is_warden else 0.55
		$Hitbox.shape = shape
		$Hitbox.position.y = 0.72 if is_warden else 0.595
	else:
		$Hitbox.shape = null

func reset(rng: RandomNumberGenerator, light: float) -> void:
	position = home
	velocity = Vector3.ZERO
	awake = false
	phase = rng.randf_range(0, TAU)
	delay = 0 if is_warden else rng.randi_range(35, 100)
	charge = 0
	flash = 0.0
	brightness = light
	sprite.modulate = Color(light, light, light)
	show()
	configure()

func center() -> Vector3:
	return position + sprite.position

func destroy() -> void:
	hp = 0
	awake = false
	collision_layer = 0
	collision_mask = 0
	glow.hide()
	sprite.texture = ART.debris
	sprite.scale = Vector3(3, 1, 1)
	sprite.pixel_size = HEIGHT.debris / 80.0
	sprite.position.y = HEIGHT.debris / 2.0
	sprite.modulate = Color.WHITE

func animate(t: float, eye: Vector3) -> void:
	if not visible:
		return
	if hp > 0:
		var l := brightness + flash * 3.0
		sprite.modulate = Color(l, l, l)
		if kind == "drone":
			sprite.position.y = 0.68 + sin(phase) * 0.073
		if enemy:
			glow.visible = charge > 0 or flash > 0.0
			glow.position.y = sprite.position.y
			glow.modulate = Color(1.0, 0.29, 0.075, maxf(flash, 1.0 - charge * 0.025))
			glow.pixel_size = height * 1.8 / 64.0
	elif kind == "fuse":
		sprite.position.y = 0.515 + sin(t * 3.0) * 0.081
		glow.position.y = sprite.position.y
	if glow.visible:
		# Offset the halo slightly towards the eye to clear the opaque sprite.
		var facing := (eye - position).normalized()
		glow.position.x = facing.x * 0.023
		glow.position.z = facing.z * 0.023

func tick(game, index: int) -> void:
	flash = maxf(0.0, flash - 0.18)
	if not enemy or hp <= 0:
		return
	var heavy := kind == "walker"
	phase += 0.069 if heavy else 0.048
	var toward: Vector3 = game.player.position - position
	toward.y = 0
	var distance := toward.length()
	if distance > 19.0:
		awake = false
		return
	if (game.ticks + index) % 7 == 0:
		awake = (distance < 10.8 or awake) and game.sight(center(), game.player.eye())
	if not awake:
		charge = 0
		return
	delay = maxi(0, delay - 1)
	if charge > 0:
		charge -= 1
		if charge == 0:
			if game.sight(center(), game.player.eye()):
				game.combat.launch(self)
			delay = (66 if hp * 2 < WARDEN_HP else 83) if is_warden else (94 if heavy else 74) + game.rng.randi_range(0, 44)
		return
	if delay == 0 and distance < 12.5:
		charge = WINDUP if is_warden else (32 if heavy else 23)
		game.sound.play_at("charge", center())
		return
	var face := toward.normalized()
	var advance := 1.0 if distance > 5.0 else (-0.5 if distance < 2.1 else 0.0)
	var strafe := Vector3(-face.z, 0, face.x) * sin(phase * 0.63)
	velocity = (face * advance + strafe * (0.32 if heavy else 0.78)) * (0.92 if heavy else 1.54)
	move_and_slide()
	position.y = game.station.ground(position)
