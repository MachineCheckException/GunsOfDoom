extends SceneTree
const Packet = preload("res://logic/device_wire.gd")
const Gear = Packet.Gear
var checks := 0
var failed := false

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL device packets ", label)

func _initialize() -> void:
	var source := Gear.new()
	var events := []
	source.event.connect(func(row): events.append(row))
	for kind in Packet.PROJECTILES:
		for i in 4:
			var id := source.launch(kind, events.size(), Vector3(3, 5, 6), Vector3.LEFT)
			check(id > 0, "valid shot")
	var all := Packet.pack(source.snapshot())
	check(Packet.unpack(all).records == events, "sync")
	for n in all.size():
		check(Packet.unpack(all.slice(0, n)).is_empty(), "truncation")
	for row: Dictionary in events:
		check(Packet.unpack(Packet.event(row)).records == [row], "one record")
	var one: Dictionary = events.front()
	var barrier := one.duplicate()
	barrier.kind = Gear.BARRIER
	barrier.op = Gear.FIELD
	barrier.owner = -1
	check(Packet.unpack(Packet.pack([one, barrier])).records == [one, barrier], "public barrier")
	check(Packet.unpack(Packet.pack([one, one])).is_empty(), "duplicate")
	var weird := all.duplicate()
	weird.encode_float(10, NAN)
	check(Packet.unpack(weird).is_empty(), "bad coordinate")
	for op in [Packet.USE, Packet.BUY, Packet.RECLAIM]:
		var data := Packet.request(op, 100000, 65535, Gear.FRAG)
		check(Packet.action(data, 100000) == {"op":op,"serial":65535,"kind":Gear.FRAG}, "slot command")
		check(Packet.action(data, 100001).is_empty(), "old life")
		data.append(0)
		check(Packet.action(data, 100000).is_empty(), "forged tail")
	check(Packet.unpack(Packet.inventory(55, 17, Gear.SMOKE)).kind == Gear.SMOKE, "ack")
	check(Packet.unpack(Packet.flash(147)).ticks == 147 and Packet.unpack(Packet.flash(999)).is_empty(), "flash duration")
	if not failed:
		print("PASS equipment wire ", checks, " checks, reconnect, overlap, clips, bounds")
	quit(int(failed))
