extends SceneTree
const Combat = preload("res://logic/net_combat.gd")
const Wire = Combat.Wire
const Link = preload("res://logic/arena_link.gd")
const Guns = Wire.Ballistics
const EDGE := Wire.TEAM_SLOTS - 1
var checks := 0
var failed := false
var lives := PackedInt64Array()
var heard: Array[PackedByteArray] = []
var inbox := Combat.new()

func _check(ok: bool, reason: String) -> void:
	checks += 1
	if not ok:
		failed = true
		printerr("FAIL combat: ", reason)

func _record(raw: PackedByteArray) -> void:
	heard.append(raw)

func _batch(records: Array, seq: int, tick := 900, round_id := 6) -> PackedByteArray:
	var data := PackedByteArray()
	for raw in records:
		_check(Combat.append(data, raw, tick, round_id, lives, 0), "build")
	data.encode_u32(1, seq)
	return data

func _play(data: PackedByteArray) -> bool:
	return inbox.receive(data, 0, 6, 850, _record)

func _shot(slot := EDGE) -> PackedByteArray:
	return Wire.shot(slot, Vector3.ZERO, PackedVector3Array([Vector3.ONE]), Guns.PISTOL)

func _observe() -> void:
	inbox.observe([{"slot": 0, "life": lives[0]}, {"slot": EDGE, "life": lives[EDGE]}], 0, _record)

func _timeline() -> void:
	var shot := _shot()
	var hurt := Wire.hurt(0, EDGE, 125, Vector3.ONE, 1, true, Wire.SHIELD_BROKEN)
	var kill := Wire.frag(900, 0, EDGE, Guns.PISTOL, 1)
	var payout := Wire.income(Guns.Income.RESPAWN, Guns.RESPAWN_MIN)
	var burst := _batch([shot, hurt, kill], 4)
	_observe()
	_check(not _play(_batch([shot], 4, 899, 5)), "previous round")
	_check(not _play(_batch([shot], 4, 849)), "before match")
	_check(not _play(_batch([shot], 0)), "sequence required")
	_check(not _play(_batch([kill], 4, 901)), "cause belongs to this tick")
	var broken := burst.duplicate()
	broken.resize(broken.size() - 1)
	_check(not _play(broken) and heard.is_empty(), "truncated tail cancels entire volley")
	broken = burst.duplicate()
	broken.encode_u32(broken.size() - 4, 0)
	_check(not _play(broken) and heard.is_empty(), "missing attacker generation")
	broken = burst.duplicate()
	broken.encode_float(Combat.HEADER + 4, NAN)
	_check(not _play(broken) and heard.is_empty(), "invalid origin")
	_check(_play(burst) and heard == [shot, hurt, kill], "ordered lethal shot")
	heard.clear()
	_check(not _play(burst) and not _play(_batch([hurt], 2)) and heard.is_empty(), "duplicate and reordered")
	var obsolete := _batch([hurt, kill, _shot(0), payout], 5)
	lives[0] += 1
	_observe()
	_check(_play(obsolete) and heard.is_empty(), "old local life")
	lives[0] += 1
	var ahead := _batch([payout], 7)
	_check(_play(ahead) and heard.is_empty(), "payout overtakes movement")
	_observe()
	_observe()
	_check(heard == [payout] and not _play(ahead), "payout once after spawn")
	heard.clear()
	obsolete = _batch([shot, hurt, kill, Wire.hurt(EDGE, 0, 16, Vector3.ZERO)], 8)
	lives[EDGE] += 1
	_observe()
	_check(_play(obsolete) and heard.is_empty(), "remote occupant changed")
	var fall := Wire.frag(900, 0, -1, 0, 0)
	_check(_play(_batch([fall], 9)) and heard == [fall], "no attacker for environment")
	heard.clear()
	lives[0] += 1
	for i in 50:
		_check(_play(_batch([payout], 10 + i)), "bounded queue")
	_check(inbox._pending.size() == Combat.WAIT_LIMIT, "future life queue limit")
	lives[0] += 1
	_observe()
	_check(heard.is_empty() and inbox._pending.is_empty(), "a skipped life never notifies")
	inbox = Combat.new()
	_check(_play(_batch([payout], 0xffffffff)) and _play(_batch([shot], 1)), "sequence wraps")
	inbox = Combat.new()
	heard.clear()
	_observe()
	_check(heard.is_empty() and _play(_batch([shot], 1)), "reconnect resets backlog and sequence")

func _capacity() -> void:
	inbox = Combat.new()
	heard.clear()
	_observe()
	var packet := PackedByteArray()
	var seq := 1
	for i in 60:
		var shot := _shot(i)
		if not Combat.append(packet, shot, 999, 6, lives):
			packet.encode_u32(1, seq)
			_check(packet.size() <= Wire.PACKET_LIMIT and _play(packet), "full packet")
			seq += 1
			packet.clear()
			_check(Combat.append(packet, shot, 999, 6, lives), "next packet")
	_check(not Combat.append(packet, _shot(), 1000, 6, lives), "separate ticks")
	_check(not Combat.append(packet, _shot(), 999, 7, lives), "separate rounds")
	packet.encode_u32(1, seq)
	_check(_play(packet) and heard.size() == 60 and seq > 1, "no records lost at MTU")
	for i in heard.size():
		_check(heard[i][1] == i, "slot order")

func _damage() -> void:
	var link := Link.new()
	link._slot = 0
	link._team = 0
	var impacts: Array[int] = []
	link.hurt.connect(func(_v, _a, d, _p): impacts.append(d))
	link._combat.observe([{"slot": 0, "life": lives[0]}], 0, link._dispatch)
	var values := [1, 150, 151, 255, 256, 371, Wire.MAX_HP + Guns.MAX_SHIELD]
	for amount: int in values:
		var raw := Wire.hurt(0, EDGE, amount, Vector3.UP)
		_check(raw.size() == (17 if amount <= 150 else 18), "canonical size")
		link._receive(_batch([raw], amount, 1200, 0))
	_check(impacts == values, "complete damage reaches HUD")
	var extra := Wire.hurt(0, EDGE, 150, Vector3.UP)
	extra.append(0)
	_check(not Wire.valid_hurt_packet(extra), "noncanonical large damage")
	for n in [0, Wire.MAX_HP + Guns.MAX_SHIELD + 1]:
		_check(not Wire.valid_hurt_packet(Wire.hurt(0, EDGE, n, Vector3.UP)), "impossible damage")
	link.free()

func _initialize() -> void:
	lives.resize(Wire.TEAM_SLOTS)
	for i in lives.size():
		lives[i] = i + 1
	_timeline()
	_capacity()
	_damage()
	if not failed:
		print("PASS combat events: ", checks, " checks, rounds, generation, payouts, damage and MTU")
	quit(int(failed))
