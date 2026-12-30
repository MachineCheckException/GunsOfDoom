extends RefCounted
## Equipment uses the effect slider and the existing spatial voice pool.
## Ranged weapons keep their authored shot, flight and impact mixes.
const Sound = preload("res://logic/sound.gd")
const Gear = preload("res://logic/ordnance.gd")
const Items = Gear.Items
const THROW := preload("res://art/effects/ordnance/throw.wav")
const KNIFE := preload(Items.KNIFE.effect)
const BOUNCE := preload("res://art/effects/ordnance/bounce.wav")
const BURSTS := {
	Gear.FRAG: [preload(Items.FRAG.effect), Items.FRAG.radius, Items.FRAG.db],
	Gear.FLASH: [preload(Items.FLASH.effect), Items.FLASH.radius, Items.FLASH.db],
	Gear.SMOKE: [preload(Items.SMOKE.effect), Items.SMOKE.radius, Items.SMOKE.db],
	Gear.FIRE: [preload(Items.FIRE.effect), Items.FIRE.radius, Items.FIRE.db]
}

static func _emit(sound: Sound, clip: AudioStream, pos: Vector3, radius: float, db: float) -> void:
	if sound.effect_level > 0:
		sound._spatial_clip(clip, pos, db + linear_to_db(sound.effect_level),
				sound._sound_rng.randf_range(.952, 1.048), true, radius)

static func cue(sound: Sound, record: Dictionary) -> void:
	if not sound or sound.muted:
		return
	var kind: int = record.kind
	var pos: Vector3 = record.pos
	match record.op:
		Gear.SPAWN:
			if kind == Gear.KNIFE:
				_emit(sound, KNIFE, pos, Items.KNIFE.radius, Items.KNIFE.db)
			elif BURSTS.has(kind):
				_emit(sound, THROW, pos, 12, -9)
		Gear.BOUNCE:
			var velocity: Vector3 = record.vel
			var strength := clampf(velocity.length() / 7.0, 0.0, 1.0)
			_emit(sound, BOUNCE, pos, 17, lerpf(-21, -6, strength))
		Gear.FIELD, Gear.END:
			if kind in [Gear.BOLT, Gear.HAMMER]:
				sound.impact(kind, pos)
			elif kind == Gear.KNIFE:
				sound.impact(Gear.Rules.BLADE, pos)
			elif BURSTS.has(kind):
				var row: Array = BURSTS[kind]
				_emit(sound, row[0], pos, row[1], row[2])

static func flyby(sound: Sound, kind: int, from: Vector3, to: Vector3, listener: Vector3) -> bool:
	if kind not in [Gear.BOLT, Gear.HAMMER] or not sound or sound.muted:
		return false
	var delta := to - from
	var t := (listener - from).dot(delta) / maxf(.000001, delta.length_squared())
	if t > 1:
		return false
	# Play once at the closest point, even when the shooter was inaudibly
	# far away at launch or a long render frame skips past the listener.
	var place := from + delta * maxf(t, 0)
	var radius := Sound.Acoustics.radius(kind, &"flight")
	if place.distance_squared_to(listener) >= radius * radius:
		return false
	sound.flight(kind, place)
	return true
