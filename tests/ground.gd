extends SceneTree
const Arena = preload("res://logic/arena_match.gd")
const FloorGear = Arena.FloorGear
const Guns = Arena.Ballistics
var room := Arena.new()
var failed := false

func _initialize() -> void:
	root.add_child(room)
	_run.call_deferred()

func box(pos: Vector3, size: Vector3) -> void:
	var node := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var solid := BoxShape3D.new()
	solid.size = size
	shape.shape = solid
	node.position = pos
	node.add_child(shape)
	root.add_child(node)

func check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL ground: ", why)
		failed = true

func _run() -> void:
	box(Vector3.DOWN * 0.5, Vector3(30, 1, 30))
	box(Vector3(0, 1, 0.5), Vector3(1, 2, 0.05))
	await physics_frame
	var a := room._create_fighter(1)
	var b := room._create_fighter(2)
	var c := room._create_fighter(3, 5)
	var g := room.ground
	g.enabled = true
	for player: Arena.Fighter in [a, b, c]:
		player.body.equip_slots()
		player.body.position = Vector3.ZERO
	a.body.take_weapon(3, 8)
	a.body.armor = 50
	b.body.take_weapon(1, 13)
	b.body.select(1, null)
	room._die(a, null)
	check(g.items.size() == 1, "one drop on death")
	if not g.items:
		quit(1)
		return
	var item: Dictionary = g.items.values()[0]
	var packet := g.packet(0)
	var parsed := FloorGear.unpack(packet)
	var props := preload("res://logic/ground_view.gd").new()
	root.add_child(props)
	props.refresh(parsed.items)
	var gun: Node3D = props.props[item.id]
	var parts := gun.find_children("*", "MeshInstance3D", true, false)
	check(not parts.is_empty(), "visible pickup")
	for part: MeshInstance3D in parts:
		var paint := part.material_override as ShaderMaterial
		check(paint and paint.shader == preload("res://shaders/operator.gdshader"), "unlit map pickup colours")
	props.clear()
	check(props.props.is_empty(), "remove pickup model")
	check(item.weapon == 3 and item.rounds == 8 and parsed.items[item.id].rounds == 8, "one primary with exact ammunition")
	check(g.place(Guns.BLADE, 1, Vector3.ZERO, 0) == 0 and not g.place(Guns.PISTOL, 7, Vector3.ZERO, 0), "no sidearms")
	for i in range(6, packet.size()):
		check(FloorGear.unpack(packet.slice(0, i)).is_empty(), "truncation")
	for edit in [[9, Guns.LIGHT_SHIELD], [10, 31], [9, 0]]:
		var bad := packet.duplicate()
		bad[edit[0]] = edit[1]
		check(FloorGear.unpack(bad).is_empty(), "invalid item")
	var order := FloorGear.request(b.life, item.id, 1)
	b.body.position = Vector3(1.51, 0, 0)
	check(not g.take(b, order, 1, room._space), "distance")
	b.body.position = Vector3(0, 0, 1.0)
	check(not g.take(b, order, 2, room._space), "thin wall")
	b.body.position = Vector3(1.2, 0, 0)
	check(not g.take(b, FloorGear.request(b.life + 1, item.id, 1), 3, room._space), "life")
	check(not g.take(b, FloorGear.request(b.life, item.id, 2), 3, room._space), "changed slot")
	check(g.take(b, order, 4, room._space), "swap")
	check(not g.take(c, FloorGear.request(c.life, item.id, 0), 4, room._space) and not c.body.has_weapon(3), "same-tick contention")
	check(not g.take(b, order, 5, room._space), "repeated packet")
	check(b.body.weapon == 3 and b.body.ammo() == 8 and not b.body.has_weapon(1), "incoming ammo")
	check(g.items.size() == 1 and g.items.values()[0].rounds == 13 and g.items.values()[0].weapon == 1, "outgoing ammo")
	g.expire(FloorGear.LIFETIME + 3)
	check(g.items.size() == 1, "last tick")
	g.expire(FloorGear.LIFETIME + 4)
	check(g.items.is_empty(), "20 s")
	var old := g.place(1, 5, Vector3.ZERO, 50)
	for i in FloorGear.LIMIT:
		g.place(6, 100, Vector3.ZERO, 50)
	check(g.items.size() == FloorGear.LIMIT and not g.items.has(old), "oldest evicted")
	check(g.packet(51).size() <= Arena.Wire.PACKET_LIMIT, "single datagram")
	g.clear()
	check(not g.enabled and g.items.is_empty(), "reset")
	if not failed:
		print("PASS: atomic floor exchange, 20 s expiry, 1.5 m, walls, contention and bounded replication")
	quit(int(failed))
