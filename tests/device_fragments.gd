extends SceneTree
const Packet = preload("res://logic/device_wire.gd")
const Net = Packet.Net
const Gear = Packet.Gear
var failed := false
var checks := 0

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL devices ", why)

func _rows() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for i in Packet.LIMIT:
		var fixed := i >= Gear.CAP
		list.append({"id": (i - Gear.CAP if fixed else i) + 1, "op": Gear.FIELD if fixed else Gear.SPAWN,
			"kind": Gear.BARRIER if fixed else Gear.SMOKE, "owner": -1 if fixed else i % Net.TEAM_SLOTS,
			"ticks": 30, "pos": Vector3(i, 0, 0), "vel": Vector3.ZERO})
	return list

func _initialize() -> void:
	var rows := _rows()
	var inbox := Packet.new()
	var solo := (Net.PACKET_LIMIT - 3) / Packet.ROW
	check(solo == 37, "boundary")
	for count in Packet.LIMIT + 1:
		var source := rows.slice(0, count)
		var parts := Packet.sync_packets(source, count + 1)
		check((parts.size() == 1) == (count <= solo), "split threshold")
		parts.reverse()
		for i in parts.size():
			var part := parts[i]
			check(part.size() <= Net.PACKET_LIMIT, "byte limit")
			var result := inbox.receive(part)
			if i + 1 == parts.size():
				check(result.get("op") == Packet.SYNC and result.records == source, "all records restored")
			else:
				check(result.is_empty() and inbox.receive(part).is_empty(), "no partial update on duplicate")
	var previous := Packet.sync_packets(rows, 500)
	var latest := Packet.sync_packets(rows.slice(1), 501)
	check(previous.size() == 5 and inbox.receive(previous[0]).is_empty(), "five-piece maximum")
	check(inbox.receive(latest[0]).is_empty(), "newer frame")
	for part in previous:
		check(inbox.receive(part).is_empty(), "no cross-snapshot mixing")
	var result := {}
	for part in latest.slice(1):
		result = inbox.receive(part)
	check(result.get("records", []) == rows.slice(1), "missing older piece can't block new")
	check(inbox.receive(Packet.pack(rows)).is_empty(), "reject oversized wire packet")
	for part in latest:
		check(inbox.receive(part).is_empty(), "no replay")
	rows[-1] = rows[0]
	for part in Packet.sync_packets(rows, 502):
		check(inbox.receive(part).is_empty(), "reject duplicate id spanning fragments")
	rows.append(rows[0])
	check(Packet.sync_packets(rows, 503).is_empty(), "excess records")
	if not failed:
		print("PASS device_fragments checks=", checks, " rows=0..", Packet.LIMIT, " ceiling=", Net.PACKET_LIMIT)
	quit(int(failed))
