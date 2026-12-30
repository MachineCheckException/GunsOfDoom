@tool
extends Node3D
## The two surfaces share their ArrayMesh across viewports. Only the
## instance's floor material changes. The mesh contains no full-size deck.
const FLOOR := 1
@export_node_path("MeshInstance3D") var geometry: NodePath
var _low := false
var _deck: StandardMaterial3D

func set_quality(level: int) -> void:
	var compact := level == 0
	if _low == compact:
		return
	_low = compact
	if is_inside_tree():
		_apply()

func _ready() -> void:
	_apply()

func _apply() -> void:
	var model := get_node(geometry) as MeshInstance3D
	if not _deck:
		_deck = model.mesh.surface_get_material(FLOOR).duplicate()
		if Engine.is_editor_hint():
			# Preview the finished floor without persisting an override
			# (and thereby a hard reference) when editing the scene.
			RenderingServer.instance_set_surface_override_material(model.get_instance(), FLOOR, _deck.get_rid())
		else:
			model.set_surface_override_material(FLOOR, _deck)
	var folder := model.mesh.resource_path.get_base_dir()
	_deck.albedo_texture = load(folder.path_join("deck_low.res" if _low else "deck.res"))
