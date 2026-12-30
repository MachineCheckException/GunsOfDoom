extends RefCounted
## The match limit is a wire value. Its unit belongs to the scenario.
## Share the same wording between the catalogue, guest view and standings.
const Rules = preload("res://logic/party_rules.gd")
const Guns = preload("res://logic/ballistics.gd")

static func goal(r: Dictionary) -> String:
	if Rules.race_step(r):
		return "Пройти 6 этапов"
	if Rules.charge(r):
		return "Выиграть %d раунда" % r.limit
	if Rules.chamber(r) or Rules.scenario(r) == Rules.ROYALE:
		return "Один выживший"
	match Rules.scenario(r):
		Rules.HUNT, Rules.JUGGER, Rules.HEAVY_BOTS, Rules.POINT, Rules.MOVING:
			return "До %d очков" % r.limit
		Rules.RELAY: return "Пройти %d круга" % r.limit
		Rules.SURVIVAL: return "Отбить 5 волн"
		Rules.INFECTION, Rules.INFECTED_BOTS: return "Выжить до конца"
		Rules.FLAGS: return "До %d доставок" % r.limit
		Rules.PAYLOAD: return "Пройти 3 рубежа"
		Rules.TOURNAMENT: return "Финал до 2 побед"
		Rules.MISSION: return "Выйти вдвоём"
		Rules.ESCAPE: return "Вывезти кейс"
	return "До %d убийств" % r.limit if r.limit else "По времени"

static func time_label(r: Dictionary) -> String:
	if Rules.charge(r):
		return "Бой"
	match Rules.scenario(r):
		Rules.TOURNAMENT: return "Дуэль"
		Rules.SURVIVAL: return "Закупка"
		Rules.PAYLOAD: return "На попытку"
	return "Время"

static func duration(r: Dictionary) -> String:
	if Rules.charge(r):
		return "90 с"
	match Rules.scenario(r):
		Rules.TOURNAMENT: return "30 с"
		Rules.SURVIVAL: return "15 с"
		Rules.MISSION: return "4 мин"
	return "%d мин" % r.minutes if r.minutes else "Без лимита"

static func format_name(r: Dictionary) -> String:
	if Rules.co_op(r):
		return "Один отряд"
	if Rules.infection(r):
		return "Люди и заражённые"
	if Rules.jugger(r):
		return "Один против всех"
	if Rules.scenario(r) == Rules.TOURNAMENT:
		return "Дуэли на выбывание"
	return "Команды" if r.mode == Rules.TEAMS else "Каждый за себя"

static func places(r: Dictionary) -> String:
	if Rules.co_op(r):
		return "1–%d" % r.size if r.size > 2 else str(r.size)
	return "%d на %d" % [r.size, r.size] if r.mode == Rules.TEAMS else str(r.size)

static func bot_status(r: Dictionary) -> String:
	if Rules.co_op(r):
		return "Противники"
	if not r.bots:
		return "Нет"
	var limit: int = r.get("bot_limit", 0)
	return "До %d" % limit if limit else "Да"

static func loadout(r: Dictionary) -> String:
	if Rules.chamber(r):
		return "DART + нож"
	if Rules.jugger(r):
		return "PULSE или RIVET"
	if Rules.infection(r):
		return "Винтовка или нож"
	match Rules.scenario(r):
		Rules.MIRROR: return "Смена каждые 30 с"
		Rules.ROYALE: return "DART + нож"
	if Rules.race_step(r):
		return "Гонка"
	var weapon := Rules.fixed_weapon(r)
	if not weapon:
		return ""
	return Guns.weapon_name(weapon) + ("" if Rules.single_weapon(r) else " + DART")

static func role(state: Dictionary, side: int) -> String:
	if Rules.charge(state.rules):
		return "Атака" if side == Rules.attack(state) else "Защита"
	if Rules.scenario(state.rules) == Rules.PAYLOAD:
		return "Атака" if side + 1 == state.objective.get("stage", 1) else "Защита"
	return ""

static func details(r: Dictionary) -> String:
	if Rules.scenario(r) == Rules.ROYALE:
		return "%d мест · 3 сужения · с ботами" % r.size
	if Rules.scenario(r) == Rules.TOURNAMENT:
		return "1×1 · PULSE · без ботов"
	if Rules.scenario(r) == Rules.MISSION:
		return "Вдвоём · 4 мин · 3 попытки"
	if Rules.scenario(r) == Rules.SURVIVAL:
		return "1–5 игроков · 5 волн ботов"
	if Rules.infection(r):
		return "%d–%d игроков · 3 мин · " % [Rules.minimum(r), r.size] + ("с ботами" if r.bots else "без ботов")
	var parts := ["%d×%d" % [r.size, r.size] if r.mode == Rules.TEAMS else "Мест %d" % r.size]
	if r.minutes:
		parts.append(duration(r))
	if Rules.scenario(r) == Rules.PAYLOAD:
		parts.append("3 рубежа")
	elif Rules.race_step(r):
		parts.append("6 этапов")
	elif Rules.chamber(r):
		parts.append("3 жизни")
	elif r.limit:
		parts.append(goal(r).to_lower())
	parts.append("с ботами" if r.bots else "без ботов")
	return " · ".join(parts)

static func note(r: Dictionary) -> String:
	if Rules.charge(r):
		return "После 3 раундов меняемся базами"
	if Rules.infection(r):
		return "На разбег даётся 8 секунд"
	if Rules.jugger(r):
		return "1 очко за 5 секунд в роли"
	if Rules.chamber(r):
		return "3 жизни · без перезарядки"
	if Rules.race_step(r):
		return "По 2 убийства на этап" if Rules.race_step(r) == 2 else "По 1 убийству на этап"
	match Rules.scenario(r):
		Rules.LONG_DUEL: return "Без покупок и щитов"
		Rules.ROYALE: return "Ищите оружие на земле"
		Rules.SURVIVAL: return "Вместе против волн ботов"
		Rules.MISSION: return "На отряд даётся 3 попытки"
		Rules.POINT: return "1 очко за секунду удержания"
		Rules.MOVING: return "Смена точки каждые 45 секунд"
		Rules.FLAGS: return "Свой флаг должен быть на базе"
		Rules.PAYLOAD: return "По одной попытке у каждой стороны"
		Rules.ESCAPE: return "Выберите один из двух выходов"
		Rules.RELAY: return "Убийства засчитываются по очереди"
		Rules.HUNT: return "За лидера дают 2 очка"
		Rules.CLASSIC: return "Автоогонь разрешён" if r.get("auto_fire", false) else "Автоогонь выключен"
	return "Правила заданы режимом"
