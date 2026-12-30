extends "res://tests/charge_sites.gd"
## Play all two-site cases on Shift. Check the first five starting positions
## again after the role swap, including the third player in the central bay.
func _initialize() -> void:
	card = Rules.CHARGE_FIVE
	size = 5
	arena = Room.Layout.FACTORY
	super._initialize()

func _bases() -> void:
	super._bases()
	var shape := CylinderShape3D.new()
	shape.radius = Room.Runner.RADIUS
	shape.height = Room.Runner.STANDING
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = Room.Layout.mask(arena)
	for f: Room.Fighter in room.fighters.values():
		var center := f.body.position + Vector3.UP * (shape.height * 0.5 + 0.03)
		query.transform = Transform3D(Basis.IDENTITY, center)
		_check(room._space.intersect_shape(query, 1).is_empty(), "spawn inside factory machinery")

func _sides() -> void:
	super._sides()
	_start(card)
	_open()
	var guard: Room.Fighter = mode.by_slot(Wire.TEAM_SIZE)
	var at := mode.sites[1]
	_place(guard, at)
	for i in size:
		var carrier: Room.Fighter = mode.by_slot(i)
		_place(carrier, at)
		_step()
		_check(mode.status.carrier == i and not mode.dropped.is_finite(), "pickup skipped teammate")
		if i == size - 1:
			_plant(carrier, 1)
			break
		mode.press(carrier, true)
		_step(50)
		_check(mode.status.progress == 50, "hold at raised gallery")
		_kill(guard, carrier)
		_step()
		_check(mode.dropped.distance_to(at) < 0.02 and mode.status.carrier < 0 and not mode.status.progress,
				"gallery floor, hold or defender pickup")
		_state()
	_check(guard.kills == size - 1 and room.scores == [0, 0] and mode.status.out == (1 << (size - 1)) - 1, "last attacker")
	_until()
	_check(room.scores == [1, 0] and "взорвался" in mode.status.reason, "last carrier")
