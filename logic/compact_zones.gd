extends RefCounted
## Compact rooms retain their own callouts even where Dust's global
## classifier would name the next courtyard or a different floor.
static func long_a(p: Vector3) -> String:
	if p.z < -50:
		if p.y < -1:
			return "Под мостом"
		return "Поворот к A" if p.x > 31 else "Подъём на A"
	if p.x < 14:
		return "Уступ моста"
	if p.z > -28.2:
		return "Ворота лонга" if p.x < 26 else "Южный угол"
	return "Северный лонг" if p.z < -38 else "Южный лонг"

static func mid(p: Vector3) -> String:
	if p.z > -15.5:
		return "Верхний мид"
	if p.z < -36.8 and p.x > -12.1 and p.x < -5.3:
		return "Ступени"
	if p.z < -32.4:
		return "Нижний мид" if p.y < -.4 else "Выход на шорт"
	return "Шорт" if p.x > -6 else "Спуск по миду"

static func tunnels(p: Vector3) -> String:
	if p.z < -34.2:
		return "Выход к B"
	if p.z > -25:
		return "Вход со двора"
	if p.x < -47.7:
		return "Склад"
	if p.x > -36.8:
		return "Боковой вход"
	return "За ящиками" if p.z > -29 else "Развилка"

static func site_b(p: Vector3) -> String:
	if p.z < -69:
		return "Задний двор"
	if p.z < -65.8 and p.x > -44.4 and p.x < -40.5:
		return "Ступени B"
	if p.z < -60:
		return "Точка B" if p.x < -44.4 else "Ворота B"
	if p.z < -56:
		return "Подход к B"
	if p.z > -48:
		return "Дальний проход"
	return "Западный двор" if p.x < -43 else "Восточный двор"
