extends RefCounted
## Low-poly flight props have a single material and point down local -Z.
## Field geometry is world-scale and never depends on the quality setting.
const Gear = preload("res://logic/ordnance.gd")
const SMOKE_SHADER := preload("res://art/ordnance/smoke.gdshader")
const VAPOR_SHADER := preload("res://art/ordnance/vapor.gdshader")
const FIRE_SHADER := preload("res://art/ordnance/fire.gdshader")
const DARK := Color("242f3a")
const STEEL := Color("6b8898")
const WHITE := Color("f6efdb")
const COLORS := {
	Gear.BOLT: Color("60efff"), Gear.HAMMER: Color("ffac34"),
	Gear.FRAG: Color("ff6841"), Gear.FLASH: Color("fff5be"),
	Gear.SMOKE: Color("88c7ce"), Gear.FIRE: Color("ff903a"),
	Gear.KNIFE: Color("e1ece9")
}
const SIDES := 10
const SECTORS := 48

static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	st.set_color(tint)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, tint: Color) -> void:
	_triangle(st, a,b,c,tint)
	_triangle(st, a,c,d,tint)

static func _band(st: SurfaceTool, z: float, z2: float, radius: float, r2: float, color: Color) -> void:
	for i in SIDES:
		var a := Vector3.RIGHT.rotated(Vector3.BACK, TAU * i / SIDES)
		var b := Vector3.RIGHT.rotated(Vector3.BACK, TAU * (i+1) / SIDES)
		var shade := .30 * (1.0 - a.dot(Vector3(.5,.8,0)))
		_quad(st, a*radius + Vector3.BACK*z, b*radius + Vector3.BACK*z,
				b*r2 + Vector3.BACK*z2, a*r2 + Vector3.BACK*z2, color.darkened(shade))

static func _fin(st: SurfaceTool, i: int, length: float, width: float, tint: Color) -> void:
	var axis := Vector3.RIGHT.rotated(Vector3.BACK, i * PI * .5)
	var a := Vector3.BACK * length
	_quad(st, a*.42, a*.70 + axis*width, a + axis*width, a*.90, tint)

static func flight(kind: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(material)
	var paint: Color = COLORS[kind]
	match kind:
		Gear.BOLT:
			_band(st, -.29,-.19,0,.026,WHITE)
			_band(st, -.19,-.16,.026,.012,paint)
			_band(st, -.16,.22,.012,.012,DARK)
			for i in 4:
				_fin(st,i,.24,.051,paint)
			_band(st,.22,.25,.016,0,WHITE)
		Gear.HAMMER:
			_band(st,-.20,-.11,.008,.072,paint)
			_band(st,-.11,.025,.072,.077,DARK)
			_band(st,.025,.065,.077,.077,paint)
			_band(st,.065,.15,.077,.054,STEEL)
			_band(st,.15,.165,.054,0,WHITE)
			for i in 4:
				_fin(st,i,.18,.099,paint)
		Gear.KNIFE:
			_band(st,.013,.124,.016,.013,DARK)
			_band(st,.124,.145,.013,0,STEEL)
			_band(st,0,.013,.034,.034,Color("ff8437"))
			for i: int in [-1, 1]:
				var side := Vector3.UP * .009 * i
				_triangle(st,Vector3.FORWARD*.19,side,Vector3.RIGHT*.029,paint)
				_triangle(st,Vector3.FORWARD*.19,side,Vector3.LEFT*.029,STEEL)
		_:
			_band(st,-.096,-.069,0,.029,STEEL)
			_band(st,-.069,-.051,.029,.056,DARK)
			_band(st,-.051,-.017,.056,.063,paint)
			_band(st,-.017,.014,.063,.063,DARK)
			_band(st,.014,.053,.063,.057,paint)
			_band(st,.053,.07,.057,.044,STEEL)
			_band(st,.07,.073,.044,0,DARK)
			# White index tabs remain distinguishable on a dim screen.
			for i in range(1, kind - Gear.FRAG + 2):
				var side := Vector3.RIGHT.rotated(Vector3.BACK,i*.68)
				var u := Vector3.BACK.cross(side)*.009
				var v := Vector3.BACK*.011
				var a := side*.064
				_quad(st, a-u-v, a-u+v, a+u+v, a+u-v, WHITE)
	return st.commit()

# A broken amber ring sits just above the floor. All resting blades
# share one mesh with normal depth testing, including the four steel tabs.
static func knife_ring() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(material)
	for i in 32:
		if i % 8 in [1,7]:
			continue
		var a := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 32)
		var b := Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / 32)
		var tab := i % 8 == 0
		var inner := .135 if tab else .189
		_quad(st, a * .208, b * .208, b * inner, a * inner, WHITE if tab else Color("ff9b41"))
	return st.commit()

static func smoke() -> SphereMesh:
	var cloud := SphereMesh.new()
	cloud.radius = Gear.SMOKE_RADIUS
	cloud.height = Gear.SMOKE_RADIUS * 2
	cloud.radial_segments = 48
	cloud.rings = 27
	var vapor := ShaderMaterial.new()
	vapor.shader = SMOKE_SHADER
	cloud.material = vapor
	return cloud

static func _vertex(st: SurfaceTool, p: Vector3, u: float, v: float) -> void:
	st.set_uv(Vector2(u,v))
	st.add_vertex(p)

static func _flame(st: SurfaceTool, p: Vector3, w: Vector3, h: Vector3) -> void:
	_vertex(st, p-w, 0,0)
	_vertex(st, p+w, 1,0)
	_vertex(st, p+h+w, 1,1)
	_vertex(st, p-w, 0,0)
	_vertex(st, p+h+w, 1,1)
	_vertex(st, p+h-w, 0,1)

static func vapor() -> ArrayMesh:
	# A Fibonacci shell supplies the thin moving fringe. The opaque sphere
	# remains present, independent of the client frame rate or preset.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := ShaderMaterial.new()
	material.shader = VAPOR_SHADER
	st.set_material(material)
	const COUNT := 172
	for i in COUNT:
		var y := 1.0 - (i + .5) * 2 / COUNT
		var r := sqrt(1.0 - y*y)
		var a := i * 2.39996323
		var p := Vector3(cos(a)*r,y,sin(a)*r) * (Gear.SMOKE_RADIUS-.12)
		st.set_color(Color(fposmod(i*.141,1.),fposmod(i*.734,1.),.56+.23*y+.17*sin(i*1.73)))
		_flame(st,p,Vector3.ZERO,Vector3.ZERO)
	var mesh := st.commit()
	mesh.custom_aabb = mesh.get_aabb().grow(1.2)
	return mesh

static func fire(origin: Vector3, space: PhysicsDirectSpaceState3D, mask: int) -> ArrayMesh:
	# Bake the pool once at ignition. Clip the visual front to the same
	# solid cover that blocks damage, also below waist-height obstacles.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var material := ShaderMaterial.new()
	material.shader = FIRE_SHADER
	st.set_material(material)
	var seed_rng := RandomNumberGenerator.new()
	seed_rng.seed = 1523
	var ray := PhysicsRayQueryParameters3D.new()
	ray.collision_mask = mask
	var rim := PackedVector3Array()
	var supported := Gear.Surface.ground(space,ray,origin).is_finite()
	for i in SECTORS:
		var d := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / SECTORS)
		rim.append(Gear.Surface.edge(space,ray,origin,d,Gear.FIRE_RADIUS,supported))
	for i in SECTORS:
		var a := rim[i]
		var b := rim[(i+1)%SECTORS]
		st.set_color(Color(seed_rng.randf(), seed_rng.randf(), .1))
		_vertex(st,Vector3.ZERO,0,-.01)
		_vertex(st,a,1,-1)
		_vertex(st,b,1,-1)
	for i in SECTORS * 2:
		var c := i % SECTORS
		var d := rim[c].lerp(rim[(c+1)%SECTORS], .5)
		if d.length_squared() < .12:
			continue
		st.set_color(Color(seed_rng.randf(), seed_rng.randf(), .1))
		var scale := .62 + .33*seed_rng.randf() if i < SECTORS else .59*seed_rng.randf()
		var height := Vector3.UP * (.39 + seed_rng.randf()*.79)
		var width := .21 + seed_rng.randf()*.27
		_flame(st, d*scale, Vector3.RIGHT*width, height)
		_flame(st, d*scale, Vector3.BACK*width, height)
	return st.commit()
