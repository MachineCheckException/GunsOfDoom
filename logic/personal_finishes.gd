extends RefCounted
## Purely local enamel swatches. Index 0 preserves the original vertex paint.
const TITLES := ["Заводская", "Медь", "Лагуна", "Сирень", "Шалфей", "Иней"]
const COLORS := [Color.WHITE, Color("f39958"), Color("40d2d5"), Color("c691f8"),
		Color("a9d372"), Color("e1f3ff")]

static func tint(id: int) -> Vector4:
	if id <= 0 or id >= COLORS.size():
		return Vector4.ZERO
	var color: Color = COLORS[id].srgb_to_linear()
	return Vector4(color.r, color.g, color.b, 1)
