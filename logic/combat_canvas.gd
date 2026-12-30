extends "res://logic/arena_canvas.gd"
## These readouts are also the touch targets. Desktop uses the same drawings
## with key hints. No camera, combat or input state is changed by the HUD.
const GunsHUD = preload("res://logic/ballistics.gd")
enum WeaponHint { NONE, HIP, WINDING, READY, BURST_0, BURST_1, BURST_2, BURST_3 }
const LOCATIONS := {
	"T SPAWN": "База красных", "CT SPAWN": "База жёлтых",
	"A SITE": "Точка A", "B SITE": "Точка B", "B DOORS": "Ворота B",
	"A RAMP": "Подъём на A", "SHORT A": "Шорт", "MID DOORS": "Ворота на миде",
	"UPPER TUNNEL": "Верхний тоннель", "LOWER TUNNEL": "Нижний тоннель",
	"OUTSIDE B": "Перед B", "PIT": "Яма", "LONG A": "Лонг",
	"LONG DOORS": "Ворота лонга", "OUTSIDE LONG": "Перед лонгом", "MID": "Мид"
}

func area_name(place: String) -> String:
	return LOCATIONS.get(place, place)

func location_readout(at: Vector2, place: String, touch: bool) -> void:
	var title := area_name(place)
	var gap := 27 if touch else 37
	var width := maxf(gap + 44, gap + 10 + measure(title, 12, true))
	cut(Rect2(at.x, at.y, width, 24))
	var mid := at + Vector2(15, 12)
	if touch:
		# Two folded leaves around the position marker.
		stroke(mid, [Vector2(-7, 5), Vector2(-7,-5), Vector2(-2, -7), Vector2(3, -5),
			Vector2(7, -7), Vector2(7, 4), Vector2(2, 6), Vector2(-2, 4), Vector2(-7, 6)], CHALK, 1.25)
		draw_colored_polygon(PackedVector2Array([mid + Vector2(-2, -3.2), mid + Vector2(4, 0.8), mid + Vector2(-2.7, 2.2)]), ORANGE)
	else:
		keycap(at.x + 19, mid.y, "Tab")
	caption(at.x + gap, mid.y - 0.3, title, 12, CHALK, LEFT, true)

func health_readout(at: Vector2, health: int, protection: int) -> void:
	var hp := clampi(health, 0, 100)
	var armor := clampi(protection, 0, GunsHUD.MAX_SHIELD)
	var color := DANGER if hp <= 30 else CHALK
	cut(Rect2(at, Vector2(85, 27)))
	var c := at + Vector2(12, 12)
	draw_rect(Rect2(c - Vector2(5, 1.7), Vector2(10, 3.4)), color)
	draw_rect(Rect2(c - Vector2(1.7, 5), Vector2(3.4, 10)), color)
	caption(at.x + 34, at.y + 11, str(hp), 20, color, MID, true)
	var ice := BLUE if armor else Color(LIGHT, 0.68)
	shield_shape(at + Vector2(58, 12), 5, ice)
	caption(at.x + 71, at.y + 12, str(armor), 14, ice, MID, true)
	var start := at + Vector2(7, 21)
	draw_rect(Rect2(start, Vector2(42, 2)), DIVIDER)
	draw_rect(Rect2(start + Vector2(46, 0), Vector2(24, 2)), DIVIDER)
	if hp:
		draw_rect(Rect2(start, Vector2(42.0 * hp / 100, 2)), color)
	if armor:
		draw_rect(Rect2(start + Vector2(46, 0), Vector2(24.0 * armor / GunsHUD.MAX_SHIELD, 2)), ice)

func credits_readout(at: Vector2, credits: int, online: bool, touch: bool) -> void:
	var width := 88.0 if touch else 106.0
	cut(Rect2(at, Vector2(width, 25)))
	var y := at.y + 12.5
	if touch:
		# Latch, handle and lid make the supply case distinct from reload.
		var c := at + Vector2(16, 13)
		stroke(c, [Vector2(-3, -4), Vector2(-3,-7), Vector2(3,-7), Vector2(3,-4)], ORANGE, 1.45)
		draw_rect(Rect2(c - Vector2(8, 4.5), Vector2(16, 10)), ORANGE)
		draw_rect(Rect2(c - Vector2(8, 1.5), Vector2(16, 1.3)), COAL)
		draw_rect(Rect2(c - Vector2(2, 1.5), Vector2(4, 3)), COAL)
	else:
		keycap(at.x + 14, y, "B")
	if not online:
		caption(at.x + 30, y, "Магазин", 12, CHALK, LEFT, true)
	elif touch or credits >= 10000:
		var price := str(credits)
		caption(at.x + 30, at.y + 7, "Магазин", 9, LIGHT)
		caption(at.x + 30, at.y + 17, price, 13 if price.length() > 6 else 14, ORANGE, LEFT, true)
	else:
		caption(at.x + 26, y, "Магазин", 11)
		caption(at.x + 97, y, str(credits), 13, ORANGE, RIGHT, true)

static func weapon_hint(p, rounds: int) -> int:
	if p.hp <= 0:
		return WeaponHint.NONE
	match p.weapon:
		GunsHUD.PIKE:
			if not p.reload_ticks and p.aim_blend < GunsHUD.SCOPE_IN:
				return WeaponHint.HIP
		GunsHUD.TRIDENT:
			# The server and local prediction both track the remaining salvo.
			# Once it ends, show the next burst only after the trigger resets.
			var count: int = p.salvo
			if not p.salvo and not p.cooldown and not p.trigger_locked and not p.reload_ticks:
				count = 3
			return WeaponHint.BURST_0 + clampi(count, 0, mini(rounds, 3))
		GunsHUD.BOLT:
			return WeaponHint.WINDING if p.reload_ticks or p.cooldown or not rounds else WeaponHint.READY
	return WeaponHint.NONE

func _ammo_hint(at: Vector2, hint: int) -> void:
	if hint >= WeaponHint.BURST_0:
		var count := hint - WeaponHint.BURST_0
		caption(at.x - 10, at.y, str(count), 9, CHALK if count else LIGHT, MID, true)
		for i in 3:
			var ink := ORANGE if i < count else DIVIDER
			var p := at + Vector2(-1 + 5 * i, 0)
			draw_rect(Rect2(p - Vector2(1.5, 2), Vector2(3, 5)), ink)
			draw_colored_polygon(PackedVector2Array([p + Vector2(-1.5, -2), p + Vector2(0, -4), p + Vector2(1.5, -2)]), ink)
	else:
		var text := "Разброс" if hint == WeaponHint.HIP else ("Взвод" if hint == WeaponHint.WINDING else "Готов")
		caption(at.x, at.y, text, 8, BLUE if hint == WeaponHint.READY else ORANGE, MID, true)

static func paired_rounds(total: int) -> Vector2i:
	# Right pistol opens the pair. After its shot the left magazine has
	# the extra round, even if the pair changed hands on the ground.
	return Vector2i((total + 1) >> 1, total >> 1)

func ammo_readout(at: Vector2, weapon_id: int, rounds: int, active_reload: bool, touch: bool, chamber := false,
		hint := WeaponHint.NONE) -> void:
	cut(Rect2(at, Vector2(94, 25)))
	var capacity := 1 if chamber else GunsHUD.capacity(weapon_id)
	var color := DANGER if rounds <= capacity / 6 and not active_reload else CHALK
	var y := at.y + 12.5
	if touch:
		for side: int in [-1, 1]:
			var r := Vector2(side * 4.5, side * -1.7)
			stroke(at + Vector2(12, 12.5), [Vector2(-r.x, r.y), r, r + Vector2(-2.8,-2.8) * side], CHALK, 1.3)
	else:
		keycap(at.x + 12, y, "Q")
	if weapon_id == GunsHUD.BLADE:
		caption(at.x + 54, y, "BLADE", 13, CHALK, MID, true)
		return
	# Reserve the three-digit counter even below 100 to avoid a layout jump.
	# The panel and its draggable touch target keep their existing dimensions.
	var wide := capacity >= 100
	var name_px := 9 if wide else (8 if weapon_id == 2 else 10)
	var name_x := at.x + (32.0 if wide else 36.5)
	if hint != WeaponHint.NONE:
		caption(name_x, y - 5, GunsHUD.weapon_name(weapon_id), 9, CHALK, MID, true)
		_ammo_hint(Vector2(name_x, y + 5), hint)
	else:
		caption(name_x, y, GunsHUD.weapon_name(weapon_id), name_px, CHALK, MID, true)
	if weapon_id == GunsHUD.TWIN and not chamber:
		var pair := paired_rounds(rounds)
		var middle := at.x + 71
		caption(middle - 2, y, str(pair.x), 15, color, RIGHT, true)
		caption(middle + 2, y, str(pair.y), 15, color, LEFT, true)
		draw_line(Vector2(middle, y - 5), Vector2(middle, y + 5), LIGHT, 0.9)
		if rounds and not active_reload:
			var next := middle + (-7 if rounds & 1 else 7)
			draw_line(Vector2(next - 4, y + 8), Vector2(next + 4, y + 8), ORANGE, 1.4)
		return
	var divider := at.x + (70 if wide else 75)
	caption(divider - 1, y, str(rounds), 15 if wide else 19, color, RIGHT, true)
	caption(divider, y + 2.0, "/%d" % capacity, 9 if wide else 10, LIGHT)
