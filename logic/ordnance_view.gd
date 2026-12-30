extends Node3D
## Presentation of server trajectories. Never predicts contacts or damage.
## A complete sync silently replaces all transient world state on reconnect.
const Gear = preload("res://logic/ordnance.gd")
const Shapes = preload("res://logic/ordnance_mesh.gd")
const Audio = preload("res://logic/ordnance_audio.gd")
const Overlay = preload("res://logic/ordnance_overlay.gd")
const Trails = preload("res://logic/ordnance_trails.gd")
const Sound = preload("res://logic/sound.gd")
const EVENT_MEMORY := 192
static var _smoke_primed := false

class Prop:
	var id := 0
	var kind := 0
	var op := 0
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var bias := Vector3.ZERO
	var flight := 0.0
	var remaining := 0.0
	var ticks := 0
	var heard := false
	var owner := -1
	var body: MeshInstance3D

var quality := 1
var soft_flash := false
var mask := 0
var camera: Camera3D
var overlay: Overlay
var trails: Trails
var _sound: Sound
var _props: Dictionary[int, Prop] = {}
var _retired: Dictionary[int, bool] = {}
var _models: Dictionary[int, Mesh] = {}
var _fringe: ArrayMesh
var _cloud: SphereMesh
var _ring: ArrayMesh
var _veil := 0.0
var _ray := PhysicsRayQueryParameters3D.new()
var _dirty := false

func bind(sound: Sound, eye: Camera3D, interface: CanvasLayer) -> void:
	camera = eye
	_sound = sound
	if not trails:
		trails = Trails.new()
		trails.name = "FlightTrails"
		add_child(trails)
	if interface and not overlay:
		overlay = Overlay.new()
		overlay.name = "EquipmentWarning"
		interface.add_child(overlay)
	if not visibility_changed.is_connected(_refresh_visible):
		visibility_changed.connect(_refresh_visible)
	_refresh_visible()
	if not _smoke_primed and is_inside_tree() and DisplayServer.get_name() != "headless":
		_warm_smoke()

func _warm_smoke() -> void:
	# Compatibility compiles the opaque smoke and its moving fringe on
	# first draw. Pay that cost before the first match, in a private world.
	_smoke_primed = true
	_smoke_meshes()
	var stage := SubViewport.new()
	stage.name = "SmokeWarmup"
	stage.size = Vector2i(4, 4)
	stage.world_3d = World3D.new()
	stage.render_target_update_mode = SubViewport.UPDATE_ONCE
	var eye := Camera3D.new()
	eye.position.z = 8
	stage.add_child(eye)
	for mesh: Mesh in [_cloud, _fringe]:
		var part := MeshInstance3D.new()
		part.mesh = mesh
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stage.add_child(part)
	add_child(stage)
	RenderingServer.frame_post_draw.connect(stage.queue_free, CONNECT_ONE_SHOT)

func _smoke_meshes() -> void:
	if not _cloud:
		_cloud = Shapes.smoke()
		_fringe = Shapes.vapor()

func _refresh_visible() -> void:
	if is_instance_valid(overlay):
		overlay.visible = is_visible_in_tree()

func _exit_tree() -> void:
	if is_instance_valid(overlay):
		overlay.hide()
		overlay.queue_free()
	overlay = null

func _mask() -> int:
	if mask:
		return mask
	var body := camera.get_parent() as CollisionObject3D if camera else null
	return body.collision_mask if body else 1

func active() -> bool:
	return _dirty or not _props.is_empty() or _veil > 0.0 or (trails and (trails.bursts.size() > 0 or trails.arc.size() > 0))

func count() -> int:
	return _props.size()

func _remove(id: int) -> void:
	if _props.has(id):
		var prop := _props[id]
		prop.body.hide()
		prop.body.queue_free()
		_props.erase(id)
		_dirty = true

func clear() -> void:
	for id: int in _props.keys():
		_remove(id)
	_retired.clear()
	_veil = 0.0
	if trails:
		trails.clear()
	if is_instance_valid(overlay):
		overlay.exposure(false,0.0)
		overlay.warn(0)
	_dirty = false

func blinded() -> bool:
	return _veil > 0.0

func flash(ticks: int) -> void:
	_veil = clampi(ticks,0,Gear.FLASH_LIMIT) * Gear.DT
	_dirty = true

func preview(kind: int, origin: Vector3, dir: Vector3, space: PhysicsDirectSpaceState3D, layers: int) -> void:
	if trails:
		trails.preview(kind,origin,dir,space,layers)
		_dirty = true

func hide_preview() -> void:
	if trails and not trails.arc.is_empty():
		trails.arc.clear()
		_dirty = true

func obscured(a: Vector3, b: Vector3) -> bool:
	for id: int in _props:
		var r := _props[id]
		if r.op == Gear.FIELD and r.kind == Gear.SMOKE and Gear.crosses_smoke(a,b,r.pos):
			return true
	return false

func outstanding_knife(owner: int) -> int:
	for id: int in _props:
		var r := _props[id]
		if r.kind == Gear.KNIFE and r.owner == owner:
			return id
	return 0

func nearest_knife(owner: int, feet: Vector3, eye: Vector3, layers: int) -> int:
	var mine := outstanding_knife(owner)
	var nearest := INF
	var which := 0
	for id: int in _props:
		var r := _props[id]
		if r.op != Gear.FIELD or r.kind != Gear.KNIFE or (mine and mine != id):
			continue
		var d := feet.distance_squared_to(r.pos)
		if d < nearest and Gear.knife_reachable(r.pos, feet, eye, get_world_3d().direct_space_state, layers):
			nearest = d
			which = id
	return which

func _new_body(r: Prop) -> MeshInstance3D:
	var prop := MeshInstance3D.new()
	prop.name = "Gear%d" % r.id
	prop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	prop.position = r.pos
	if r.op != Gear.FIELD or r.kind == Gear.KNIFE:
		if not _models.has(r.kind):
			_models[r.kind] = Shapes.flight(r.kind)
		prop.mesh = _models[r.kind]
		if r.op == Gear.FIELD:
			if not _ring:
				_ring = Shapes.knife_ring()
			prop.position += Vector3.UP * .15
			prop.basis = Basis(Vector3.UP,r.id*.73) * Basis(Vector3.RIGHT,-1.28)
			var marker := MeshInstance3D.new()
			marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			marker.mesh = _ring
			marker.transform = prop.transform.affine_inverse() * Transform3D(Basis.IDENTITY, r.pos + Vector3.UP * .018)
			prop.add_child(marker)
	elif r.kind == Gear.SMOKE:
		_smoke_meshes()
		prop.mesh = _cloud
		var mist := MeshInstance3D.new()
		mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mist.mesh = _fringe
		prop.add_child(mist)
	else:
		prop.mesh = Shapes.fire(r.pos,get_world_3d().direct_space_state,_mask())
	add_child(prop)
	return prop

func _terminal(id: int) -> void:
	_remove(id)
	if _retired.size() >= EVENT_MEMORY:
		_retired.erase(_retired.keys()[0])
	_retired[id] = true

func show_event(record: Dictionary) -> void:
	_accept(record,false)

func sync(snapshot: Array) -> void:
	clear()
	for record: Dictionary in snapshot:
		if record.get("op") in [Gear.SPAWN,Gear.FIELD]:
			_accept(record,true)

func _accept(record: Dictionary, silent: bool) -> void:
	var kind: int = record.get("kind",0)
	var id: int = record.get("id",0)
	var op: int = record.get("op",0)
	var pos: Vector3 = record.get("pos",Vector3.INF)
	var vel: Vector3 = record.get("vel",Vector3.ZERO)
	var ticks: int = record.get("ticks",0)
	if id <= 0 or id > 65535 or _retired.has(id) or not Shapes.COLORS.has(kind):
		return
	if op == Gear.CLEAR:
		_terminal(id)
		return
	if not pos.is_finite() or not vel.is_finite() or op not in [Gear.SPAWN,Gear.BOUNCE,Gear.END,Gear.FIELD]:
		return
	if op == Gear.END:
		_terminal(id)
		if not silent:
			Audio.cue(_sound,record)
			if trails:
				trails.impact(kind,pos,id,quality)
		return
	if ticks <= 0 or (op == Gear.FIELD and kind not in [Gear.SMOKE,Gear.FIRE,Gear.KNIFE]):
		return
	var current: Prop = _props.get(id)
	if current:
		if current.kind != kind or op == Gear.SPAWN or current.op == Gear.FIELD:
			return
		if op == Gear.BOUNCE and ticks >= current.ticks:
			return
		if op == Gear.FIELD:
			_remove(id)
			current = null
	elif _props.size() >= Gear.CAP:
		return
	if not current:
		current = Prop.new()
		current.id = id
		current.owner = record.get("owner",-1)
		current.kind = kind
		current.pos = pos
		current.op = op
		current.body = _new_body(current)
		_props[id] = current
	current.op = op
	current.ticks = ticks
	current.remaining = ticks * Gear.DT
	current.pos = pos
	current.vel = vel
	current.flight = 0.0
	current.bias = Vector3.ZERO
	if op == Gear.SPAWN and camera and camera.global_position.distance_squared_to(pos) < .24:
		current.bias = camera.global_basis * Vector3(.135,-.105,0)
	_pose(current)
	if not silent:
		Audio.cue(_sound,record)
		if op == Gear.FIELD and kind == Gear.KNIFE and trails:
			trails.impact(kind,pos,id,quality)

func _pose(r: Prop) -> void:
	if r.op == Gear.FIELD:
		return
	r.body.position = r.pos + r.bias * (1.0 - smoothstep(.0,4.0,r.flight))
	if r.vel.is_zero_approx():
		r.body.basis = Basis(Vector3.UP,r.id*.73)
		return
	var direction := r.vel.normalized()
	var up := Vector3.UP if absf(direction.y) < .997 else Vector3.FORWARD
	var basis := Basis.looking_at(direction,up)
	if r.kind == Gear.KNIFE:
		basis *= Basis(Vector3.RIGHT,r.flight*1.35)
	elif r.kind not in [Gear.BOLT,Gear.HAMMER]:
		basis *= Basis(Vector3.RIGHT,r.flight*1.82)
	r.body.basis = basis

func _fly(r: Prop, delta: float, eye: Vector3) -> void:
	if r.vel.is_zero_approx():
		return
	var from := r.pos
	var move := Gear.displacement(r.kind,r.vel,delta)
	r.pos += move
	r.vel.y -= Gear.gravity(r.kind)*delta
	r.flight += move.length()
	if not r.heard and r.kind in [Gear.BOLT,Gear.HAMMER]:
		r.heard = Audio.flyby(_sound,r.kind,from,r.pos,eye)
	_pose(r)
	trails.trail(r.kind,r.body.position,r.vel.normalized(),r.flight)

func _warn(danger: Prop, eye: Vector3) -> void:
	if not overlay:
		return
	if not danger or obscured(eye,danger.pos):
		overlay.warn(0)
		return
	_ray.from = eye
	_ray.to = danger.pos
	_ray.collision_mask = _mask()
	if not get_world_3d().direct_space_state.intersect_ray(_ray).is_empty():
		overlay.warn(0)
		return
	var relative := camera.global_basis.inverse() * (danger.pos - eye)
	var direction := Vector2(relative.x, -relative.y)
	if relative.z > 0:
		direction.y = absf(relative.z)
	if direction.is_zero_approx():
		direction = Vector2.UP
	var offset := direction.normalized() * 62.0
	var time := 0.0 if danger.kind == Gear.FIRE and danger.op != Gear.FIELD else danger.remaining
	overlay.warn(danger.kind,offset,time)

func tick(delta: float) -> void:
	if not active() or not camera or not trails:
		return
	_dirty = false
	var eye := camera.global_position
	trails.begin(camera)
	var danger: Prop
	var best := INF
	var expired: Array[int] = []
	for id: int in _props:
		var r := _props[id]
		r.remaining -= delta
		if r.remaining <= .000001:
			if r.op == Gear.FIELD or r.remaining < -.25:
				expired.append(id)
			continue
		if r.op != Gear.FIELD:
			_fly(r,delta,eye)
		if r.kind in [Gear.FRAG,Gear.HAMMER,Gear.FLASH,Gear.FIRE]:
			var dist := eye.distance_squared_to(r.pos)
			var radius := 4.7 if r.kind == Gear.FIRE else 8.0
			if dist < minf(best,radius*radius):
				danger = r
				best = dist
	for id in expired:
		_remove(id)
	trails.finish(delta, soft_flash)
	_veil = maxf(0,_veil-delta)
	if overlay:
		var protection := .98 * smoothstep(0,.39,_veil)
		overlay.exposure(obscured(eye,eye),protection,soft_flash)
		_warn(danger,eye)
	# Discard the last cached draw the frame after its only spark expires.
	_dirty = _dirty or (trails.mesh.get_surface_count() > 0 and trails.bursts.is_empty() and trails.arc.is_empty())
