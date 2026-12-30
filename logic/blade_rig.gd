extends RefCounted
## Close-up operator pose in the local coordinates of the shoulder mount.
## At longer ranges one existing, simplified draw call carries the silhouette.
const Stroke = preload("res://logic/blade_stroke.gd")
const SHOULDER := Vector3(0.225, -0.007, -0.002)
const ELBOW := Vector3(0.282, -0.291, -0.081)
const WRIST := Vector3(0.153, -0.108, -0.219)
const READY := Vector3(0.143, -0.093, -0.310)
const POLE := Vector3(0.76, -1.0, 0.32)

var guard: MeshInstance3D
var upper: MeshInstance3D
var sleeve: MeshInstance3D
var fist: MeshInstance3D

func _piece(base: MeshInstance3D, parent: Node3D, label: String) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = "Knife" + label
	mesh.mesh = Stroke.part(label)
	mesh.material_override = base.material_override
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.layers = base.layers
	mesh.lod_bias = base.lod_bias
	parent.add_child(mesh)
	return mesh

func _init(base: MeshInstance3D, rack: Node3D, suit: String) -> void:
	guard = _piece(base, base, suit + "_Guard")
	upper = _piece(base, base, suit + "_Upper")
	sleeve = _piece(base, base, suit + "_Sleeve")
	fist = _piece(base, rack, "Fist")

func show_parts(enabled: bool) -> void:
	guard.visible = enabled
	upper.visible = enabled
	sleeve.visible = enabled
	fist.visible = enabled

func pose(rack: Node3D, change: Transform3D) -> void:
	# Tuck the free hand against the ribs before the cross-body stroke.
	var tuck := smoothstep(0.012, 0.235, -change.origin.x)
	var left := Vector3(-SHOULDER.x, SHOULDER.y, SHOULDER.z)
	var fold := Basis.from_euler(Vector3(-0.55, 0.24, 0.075) * tuck)
	guard.transform = Transform3D(fold, left - fold * left)
	var reach := SHOULDER.distance_to(ELBOW) + ELBOW.distance_to(WRIST)
	var wrist := READY + change.origin * Vector3(0.84, 0.95, 1.07)
	wrist = SHOULDER + (wrist - SHOULDER).limit_length(reach - 0.005)
	var elbow := Stroke.joint(SHOULDER, wrist, SHOULDER.distance_to(ELBOW),
			ELBOW.distance_to(WRIST), POLE)
	upper.transform = Stroke.segment(SHOULDER, ELBOW - SHOULDER, SHOULDER, elbow - SHOULDER)
	sleeve.transform = Stroke.segment(WRIST, ELBOW - WRIST, wrist, elbow - wrist)
	var grip := change.basis * Basis.from_euler(Vector3(-0.09, 0.30, 0.17))
	rack.transform = Stroke.hand_at(wrist, grip)
