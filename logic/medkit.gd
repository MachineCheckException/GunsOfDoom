extends RefCounted
## One-use personal treatment. Only the authoritative host or the private
## firing range may start a clock and write health. Damage clears the clock
## in Runner.take_hit, including a hit absorbed entirely by a shield.
const Packet = preload("res://logic/device_wire.gd")
const Runner = Packet.Net.Runner
const AMOUNT := 35
const TICKS := 2 * Packet.Gear.HZ

static func begin(body: Runner, tick: int) -> bool:
	if body.hp <= 0 or body.hp >= 100 or body.medkit_until or body.mantle.remaining \
			or body.reload_ticks or body.salvo or body.swap > 0 or body.cooldown > 0:
		return false
	body.medkit_until = tick + TICKS
	return true

static func advance(body: Runner, tick: int) -> int:
	if not body.medkit_until or body.hp <= 0:
		body.medkit_until = 0
		return Packet.INTERRUPTED
	if tick < body.medkit_until:
		return Packet.HEALING
	body.medkit_until = 0
	body.hp = mini(100, body.hp + AMOUNT)
	return Packet.CURRENT
