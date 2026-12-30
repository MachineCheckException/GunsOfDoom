extends MeshInstance3D
## Single dynamic draw for all flight trails, impacts and the local throw arc.
const Gear = preload("res://logic/ordnance.gd")
const Shapes = preload("res://logic/ordnance_mesh.gd")
const STREAK := preload("res://shaders/tracer.gdshader")
const MAX_BURSTS := 16
const ARC_STEP := Gear.DT * 3

class Burst:
	var pos: Vector3
	var tint: Color
	var speed := 0.0
	var age := 0.0
	var life := 0.0
	var flare := 0.0
	var rays := PackedVector3Array()

var bursts: Array[Burst] = []
var arc := PackedVector3Array()
var _mesh := ImmediateMesh.new()
var _begun := false
var _eye := Transform3D.IDENTITY
var _ray := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	mesh = _mesh
	var paint := ShaderMaterial.new()
	paint.shader = STREAK
	material_override = paint
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func clear() -> void:
	bursts.clear()
	arc.clear()
	_mesh.clear_surfaces()

func preview(kind: int, origin: Vector3, dir: Vector3, space: PhysicsDirectSpaceState3D, mask: int) -> void:
	arc.clear()
	if not origin.is_finite() or not dir.is_finite() or dir.is_zero_approx() or Gear.speed(kind) <= 0:
		return
	_ray.collision_mask = mask
	var pos := origin
	var vel := Gear.launch_velocity(kind,dir)
	# A short arc only, clipped to the first world contact. The authoritative
	# step handles the bounce, the fuse and any later contacts.
	arc.append(pos)
	for i in 16:
		_ray.from = pos
		_ray.to = pos + Gear.displacement(kind,vel,ARC_STEP)
		var hit := space.intersect_ray(_ray)
		if not hit.is_empty():
			arc.append(hit.position)
			break
		pos = _ray.to
		vel.y -= Gear.gravity(kind) * ARC_STEP
		arc.append(pos)

func impact(kind: int, at: Vector3, id: int, quality: int) -> void:
	var burst := Burst.new()
	burst.pos = at
	var big := kind in [Gear.HAMMER,Gear.FRAG,Gear.FLASH]
	burst.tint = Shapes.COLORS[kind]
	burst.speed = 8.5 if big else 3.9
	burst.flare = (.38 if kind == Gear.FLASH else .75) if big else .11
	burst.life = .39 if big else .18
	var quantity: int = [8,14,24][clampi(quality,0,2)] if big else 5
	var rng := RandomNumberGenerator.new()
	rng.seed = id * 1327
	for i in quantity:
		var dir := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/quantity)
		dir.y = rng.randf_range(-.24,1.9)
		burst.rays.append(dir.normalized()*rng.randf_range(.55,1.25))
	if bursts.size() >= MAX_BURSTS:
		bursts.pop_front()
	bursts.append(burst)

func begin(camera: Camera3D) -> void:
	_eye = camera.global_transform
	_mesh.clear_surfaces()
	_begun = false

func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3, tint: Color, u: float) -> void:
	if not _begun:
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_begun = true
	_mesh.surface_set_color(tint)
	_mesh.surface_set_uv(Vector2(u,0))
	_mesh.surface_add_vertex(a)
	_mesh.surface_set_uv(Vector2(u,1))
	_mesh.surface_add_vertex(b)
	_mesh.surface_set_uv(Vector2(u+1,1))
	_mesh.surface_add_vertex(c)
	_mesh.surface_set_uv(Vector2(u,0))
	_mesh.surface_add_vertex(a)
	_mesh.surface_set_uv(Vector2(u+1,1))
	_mesh.surface_add_vertex(c)
	_mesh.surface_set_uv(Vector2(u+1,0))
	_mesh.surface_add_vertex(d)

func _streak(a: Vector3,b: Vector3, color: Color, width: float) -> void:
	var side := (b-a).cross(_eye.origin-a).normalized()
	if side.is_zero_approx():
		side = _eye.basis.x
	side *= width
	_quad(a-side,a+side,b+side,b-side,color,0)

func _glow(p: Vector3, tint: Color, radius: float) -> void:
	var dx := _eye.basis.x * radius
	var dy := _eye.basis.y * radius
	_quad(p-dx-dy,p-dx+dy,p+dx+dy,p+dx-dy,tint,2)

func trail(kind: int, head: Vector3, dir: Vector3, travelled: float) -> void:
	var dist := _eye.origin.distance_to(head)
	if dist < .3:
		return
	var tint: Color = Shapes.COLORS[kind]
	var slow := kind not in [Gear.HAMMER,Gear.BOLT]
	var width := .022 if slow else .044
	width = maxf(width,minf(dist,35)*.0042)
	var len := .40 if slow else (1.7 if kind == Gear.BOLT else 1.22)
	var tail := head - dir*minf(minf(len,dist*.6),travelled)
	tint.a = .53 if slow else .93
	_streak(tail,head,tint,width)
	if kind in [Gear.HAMMER,Gear.BOLT] or dist > 5.0:
		_glow(head-dir*.08,tint,width*1.52)

func finish(delta: float, soft_flash := false) -> void:
	for i in range(bursts.size()-1,-1,-1):
		var burst := bursts[i]
		burst.age += delta
		if burst.age >= burst.life:
			bursts.remove_at(i)
			continue
		var t := burst.age / burst.life
		var tint := burst.tint
		# Keep the impact readable. The flashbang veil, warnings and throw
		# preview are separate from this short decorative burst.
		var reduce := soft_flash and burst.flare > .30
		tint.a = (1.0 - t) * (.42 if reduce else 1.0)
		var dist := (1.0 - exp(-t*2.7)) * burst.speed * burst.life * .64
		var fall := Vector3.DOWN * (6.0*burst.age*burst.age)
		for dir in burst.rays:
			var head := burst.pos + dir*dist + fall
			var start := head - (dir + Vector3.DOWN*t*.8)*minf(dist,.21)
			_streak(start,head,tint,.023*(1.0-.65*t))
		if reduce:
			continue
		var core := burst.pos + Vector3.UP*burst.flare*t*.7
		_glow(core,Color(tint,tint.a*tint.a),burst.flare*(1.0 + .6*t))
		if burst.flare > .5:
			for j in 5:
				var p := core + burst.rays[j]*dist*.65
				_glow(p, Color(tint,.54*tint.a),burst.flare*(.38+.32*t))
	if arc.size() >= 2:
		var tint := Color("ffbf4aff")
		var hand := Vector3.ZERO
		if arc[0].distance_squared_to(_eye.origin) < .24:
			hand = _eye.basis * Vector3(.18,-.21,0)
		for i in range(1,arc.size()-1):
			var a := arc[i] + hand*(1.0-smoothstep(0,4,arc[i].distance_to(arc[0])))
			var b := arc[i+1] + hand*(1.0-smoothstep(0,4,arc[i+1].distance_to(arc[0])))
			var width := maxf(.010, a.distance_to(_eye.origin)*.0078)
			_streak(a,a.lerp(b,.55),tint,width)
			_glow(a,tint,width*1.72)
		_glow(arc[-1],tint,.14)
	if _begun:
		_mesh.surface_end()
		_begun = false
