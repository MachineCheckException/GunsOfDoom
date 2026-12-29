extends "res://logic/combat_canvas.gd"
## Low-resolution weapon, reticle and wrist displays for both scenes.
const RunnerType = preload("res://logic/runner.gd")
const Player = preload("res://logic/player.gd")
const PULSE := preload("res://art/weapons/pulse.png")
const SCATTER := preload("res://art/weapons/scatter.png")
const FLASH := preload("res://art/weapons/flash.png")

func _weapon(p: Player, seconds: float, unlimited := false) -> void:
	var x := 257 + int(sin(p.bob) * p.gait * 5.0 - p.sway + p.recoil * 4.0)
	var y := 171 + int(absf(sin(p.bob)) * p.gait * 6.0 + sin(seconds * 2.7) + p.recoil * 7.0 + p.swap * 91.0)
	if p.muzzle > 0.01:
		var r := int(p.muzzle * (98.0 if p.weapon == 2 else 72.0))
		draw_texture_rect(FLASH, Rect2(x-r, y-3-r, 2*r, 2*r), false)
	if p.weapon == 2:
		var pump := maxi(0, 12 - absi(p.cooldown - 18))
		draw_texture_rect_region(SCATTER, Rect2(x-128, y-9, 256, 160), Rect2(0, pump*160, 256, 160))
	else:
		draw_texture(PULSE, Vector2(x-128, y-12))
		centered(x+39, y+75, "INF" if unlimited else str(p.cells), CORAL if p.cells < 10 else AQUA, 2)
		for i in 5:
			if p.cells > i * 30:
				bar(x+15+i*11, y+98, 8, 2, AQUA)

func _damage(p: Player) -> void:
	for i in 52:
		var a := (156.0 - i * 3.0) * p.hurt / 256.0
		var red := Color("d51b14")
		bar(i, i, 480-i*2, 1, Color(red, a))
		bar(i, 269-i, 480-i*2, 1, Color(red, a))
		bar(i, i+1, 1, 268-i*2, Color(red, a * (1.0 - p.hit_side * 0.5)))
		bar(479-i, i+1, 1, 268-i*2, Color(red, a * (1.0 + p.hit_side * 0.5)))

var reticle_color := PAPER

func _crosshair_radius(p: Player) -> int:
	if p is RunnerType:
		var radius := 211.9 * tan(p.ballistics.deviation())
		return (9 if p.weapon == 2 else 4) + roundi(radius + p.recoil * 2.6)
	return 4 + int(p.recoil * 5.0)

func _crosshair(p: Player) -> void:
	var r := _crosshair_radius(p)
	bar(239, 134, 3, 3, DARK)
	bar(240, 135, 1, 1, CORAL if p.mark > 0.0 else reticle_color)
	for s in [-1, 1]:
		if p.mark > 0.0:
			for z in [-1, 1]:
				for i in range(5, 10):
					bar(240+s*i, 136+z*i, 1, 1, DARK)
					bar(240+s*i, 135+z*i, 1, 1, CORAL)
		else:
			bar(238+s*r, 134, 5, 3, DARK)
			bar(239+s*r, 135, 3, 1, reticle_color)
			bar(239, 133+s*r, 3, 5, DARK)
			bar(240, 134+s*r, 1, 3, reticle_color)

func _gauges(p: Player, unlimited := false) -> void:
	slant(10, 111, 225, 10, 101, 259, INK)
	slant(10, 109, 225, 10, 100, 257, DARK)
	var health := CORAL if p.hp <= 30 else AQUA
	bar(10, 225, 2, 35, health)
	bar(19, 236, 13, 5, health)
	bar(23, 232, 5, 13, health)
	label(39, 231, str(p.hp), PAPER, 2)
	if p.armor > 0:
		label(78, 237, "+%d" % p.armor, AQUA)
	for i in 10:
		bar(18+i*8, 250, 7, 4, health if i * 10 < p.hp else Color("33404a"))
	var ammo := "INF" if unlimited else str(p.ammo())
	var accent := CORAL if p.ammo() < 5 else GOLD
	slant(376, 469, 225, 366, 469, 259, INK)
	slant(378, 469, 225, 368, 469, 257, DARK)
	bar(468, 225, 2, 35, accent)
	label(384, 232, "PULSE" if p.weapon == 1 else "SHELL", accent)
	label(384, 246, "01" if p.weapon == 1 else "02", MUTED)
	for k in 3:
		bar(402+k*5, 247, 3, 6, accent)
		bar(403+k*5, 246, 1, 1, accent)
	label(460 - (ammo.length()*6 - 1)*2, 236, ammo, PAPER, 2)
