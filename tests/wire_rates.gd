extends RefCounted
## One receiver. Count application bytes at the ENet boundary separately
## from the logical records after reassembly. Never retain player names.
const Net = preload("res://logic/net_wire.gd")
const Room = preload("res://logic/party_wire.gd")
const Combat = preload("res://logic/net_combat.gd")
const Device = preload("res://logic/device_wire.gd")
const Gear = Device.Gear
const KINDS := {Gear.FRAG:"FRAG", Gear.SMOKE:"SMOKE", Gear.FLASH:"FLASH", Gear.FIRE:"FIRE",
		Gear.KNIFE:"KNIFE", Gear.BARRIER:"BARRIER", Gear.MINE:"MINE", Gear.MEDKIT:"MEDKIT",
		Gear.HAMMER:"HAMMER", Gear.BOLT:"BOLT"}
const ACTIONS := ["", "SPAWN", "BOUNCE", "END", "FIELD", "CLEAR"]
const PREFIX := "ЙЙЙЙЙЙЙЙЙЙ"

class Count:
	var number := 0
	var bytes := 0
	var largest := 0

	func add(size: int) -> void:
		number += 1
		bytes += size
		largest = maxi(largest, size)

	func report(seconds: float) -> Dictionary:
		return {"n":number, "bytes":bytes, "max":largest,
				"hz":snappedf(number / seconds, .001), "Bps":snappedf(bytes / seconds, .01)}

var rx := {}
var tx := {}
var decoded := {}
var device_events := {}
var total := Count.new()
var marker := PREFIX.to_utf8_buffer().hex_encode()
var error := ""
var rosters := 0
var nick_bytes := 0
var votes := 0
var marks := 0

static func nick(index: int) -> String:
	# Sixty distinct twelve-letter names, two UTF-8 bytes per letter.
	return PREFIX + String.chr(1040 + (index >> 5)) + String.chr(1040 + (index & 31))

static func _add(items: Dictionary, key: String, size: int) -> void:
	if not items.has(key):
		items[key] = Count.new()
	items[key].add(size)

static func _report(items: Dictionary, seconds: float) -> Dictionary:
	var output := {}
	for key: String in items:
		output[key] = items[key].report(seconds)
	return output

func send(kind: String, size: int) -> void:
	if size <= 0 or size > Net.PACKET_LIMIT:
		error = "invalid outgoing packet length"
	_add(tx, kind, size)

func packet(data: PackedByteArray) -> void:
	if data.is_empty() or data.size() > Net.PACKET_LIMIT:
		error = "invalid incoming packet length"
		return
	total.add(data.size())
	var kind := data[0]
	var label: String = Room.Kind.find_key(kind) if kind >= Room.Kind.JOIN else Net.Kind.find_key(kind)
	if kind == Net.Kind.DEVICE:
		label += "." + ["?", "BUY", "USE", "SLOT", "EVENT", "SYNC", "BLIND", "RECLAIM"][data[1]]
		if data[1] == Device.EVENT:
			var detail: String = KINDS[data[6]] + "." + ACTIONS[data[3]]
			_add(device_events, detail, data.size())
	_add(rx, label, data.size())

func delivery(data: PackedByteArray) -> void:
	var kind := data[0]
	if kind in [Net.Kind.STATE, Net.Kind.FRAME]:
		if data.hex_encode().contains(marker):
			error = "nickname copied into a movement snapshot"
	elif kind not in Combat.EVENTS:
		return
	_add(decoded, Net.Kind.find_key(kind), data.size())

func room(state: Dictionary) -> void:
	rosters += 1
	for row: Dictionary in state.players:
		nick_bytes += row.name.to_utf8_buffer().size()
	if state.has("poll"):
		votes += 1
	if state.has("objective"):
		marks = maxi(marks, state.objective.marks.size())
	for i in Room.Extras.BLOCKS.size():
		var block: PackedByteArray = Room.Extras.BLOCKS[i].pack(state)
		if not block.is_empty():
			_add(decoded, ["SERIES", "OBJECTIVE", "BRACKET"][i], block.size() + 3)

func report(ticks: int, elapsed_ms: int) -> Dictionary:
	var seconds := ticks / Net.HZ
	var out := {"rx":_report(rx, seconds), "tx":_report(tx, seconds), "records":_report(decoded, seconds),
			"total":total.report(seconds), "wall_Bps":roundi(total.bytes * 1000.0 / maxi(1, elapsed_ms))}
	if rosters:
		out["tables"] = {"n":rosters, "names_bytes":nick_bytes, "votes":votes, "max_marks":marks}
	if not device_events.is_empty():
		out["events"] = _report(device_events, seconds)
	return out
