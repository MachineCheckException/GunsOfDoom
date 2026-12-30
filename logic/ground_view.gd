extends Node3D
## Pooled by serial for one match. Ground props never participate in hits.
const FloorGear = preload("res://logic/floor_gear.gd")
const Guns = FloorGear.Guns
const Rig = preload("res://logic/view_weapon.gd")
const Action = preload("res://logic/context_action.gd")
var items := {}
var props: Dictionary[int, Node3D] = {}
var _material := ShaderMaterial.new()

func _init() -> void:
	# Full has baked light only. Use the same world-space fill as a rifle
	# in a remote actor's hands, including the original vertex colours.
	_material.shader = preload("res://shaders/operator.gdshader")

func clear() -> void:
	for node: Node3D in props.values():
		node.queue_free()
	props.clear()
	items = {}

func refresh(rows: Dictionary) -> void:
	for id: int in props.keys():
		if not rows.has(id):
			props[id].queue_free()
			props.erase(id)
	items = rows
	for id: int in rows:
		if props.has(id):
			continue
		var row: Dictionary = rows[id]
		var gun := Rig.GUNS[row.weapon - 1].instantiate() as Node3D
		gun.rotation = Vector3(0, fmod(id * 1.82, TAU), PI * 0.5)
		gun.position = row.at
		gun.scale *= 1.18
		for part: MeshInstance3D in gun.find_children("*", "MeshInstance3D", true, false):
			part.material_override = _material
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.visibility_range_end = 24
		add_child(gun)
		props[id] = gun

func prompt(body: FloorGear.Runner, tick: int, action: Action) -> bool:
	var closest := {}
	var best := INF
	for row: Dictionary in items.values():
		var dist := body.position.distance_squared_to(row.at)
		if tick < row.expires and dist < best and FloorGear.can_reach(body, row, get_world_3d().direct_space_state):
			closest = row
			best = dist
	if closest.is_empty():
		return false
	var which: int = closest.weapon
	var replaced := body.replacement(which)
	var text := "Поднять %s · %d/%d" % [Guns.weapon_name(which), closest.rounds, Guns.capacity(which)]
	var hint := "Оставить " + Guns.weapon_name(replaced) if replaced else ""
	action.present(&"pickup", closest.id, text, hint)
	return true
