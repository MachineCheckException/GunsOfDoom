extends RefCounted
## Rules shared by the host controls, the packet reader and the match authority.
const Options = preload("res://logic/room_options.gd")
const OPTIONS := ["arena", "single_primary", "shields", "arsenal", "kit", "allowed_mask", "move", "series", "poll", "skill", "bot_limit", "headshots", "friendly_fire", "auto_fire", "devices"]
const LOBBY := 0
const COUNTDOWN := 1
const LIVE := 2
const RESULTS := 3
const TEAMS := 0
const FFA := 1
const NONE := 0
const TIME := 1
const LIMIT := 2
const LEFT := 3
const TEAM_SIZES := [1, 2, 3, 4, 5, 6, 10, 15, 30]
const FFA_SIZES := [2, 3, 4, 5, 6, 8, 10, 12]
const MINUTES := [3, 5, 10, 15, 0]
const LIMITS := [10, 25, 50, 100, 0, 20]
const CASH := [0, 150, 400, 1000]
const MAX_NAME := 12
const CLASSIC := 0
const LONG_DUEL := 1
const SNIPERS := 2
const GUN_GAME := 3
const QUICK_RACE := 4
const TERMINAL_BRAWL := 5
const SHIFT := 6
const ROOF_KNIVES := 7
const PAIRS := 8
const WARMUP := 9
const TRIO := 10
const WEEKEND := 11
const WEEKEND_FIVE := 12
const SNIPER_PAIRS := 13
const CHAMBER := 14
const CHAMBER_MID := 15
const HEADS := 16
const PRECISION := 17
const MIRROR := 18
const HUNT := 19
const RELAY := 20
const SURVIVAL := 21
const INFECTION := 22
const INFECTED_BOTS := 23
const JUGGER := 24
const HEAVY_BOTS := 25
const POINT := 26
const MOVING := 27
const FLAGS := 28
const PAYLOAD := 29
const CHARGE_ONE := 30
const CHARGE := 31
const CHARGE_FIVE := 32
const TOURNAMENT := 33
const MISSION := 34
const ROYALE := 35
const ESCAPE := 36
const BARRAGE := 37
# One stable number identifies a complete published card. Only classic
# rooms have freely editable fields. Keep their original six-key shape.
const CARDS := {
	LONG_DUEL: {"title": "Дуэль на Long", "summary": "Long · PULSE + DART", "arena": 1,
		"weapon": 1, "mode": TEAMS, "size": 1, "minutes": 5, "limit": 10},
	SNIPERS: {"title": "Только снайперы", "summary": "Long · только PIKE", "arena": 1,
		"weapon": 4, "mode": TEAMS, "size": 1, "minutes": 5, "limit": 10, "single": true},
	GUN_GAME: {"title": "Оружейная гонка", "summary": "Mid · 2 убийства на ствол", "arena": 2,
		"weapon": 1, "mode": FFA, "size": 6, "minutes": 5, "limit": 12, "single": true, "race": 2},
	QUICK_RACE: {"title": "Быстрая гонка", "summary": "Mid · 1 убийство на ствол", "arena": 2,
		"weapon": 1, "mode": FFA, "size": 6, "minutes": 5, "limit": 6, "single": true, "race": 1},
	TERMINAL_BRAWL: {"title": "Перегрузка", "summary": "Терминал · PULSE + DART", "arena": 5,
		"weapon": 1, "mode": FFA, "size": 6, "minutes": 5, "limit": 20},
	SHIFT: {"title": "Смена", "summary": "Завод · команды 3×3 · магазин", "arena": 6,
		"mode": TEAMS, "size": 3, "bots": true, "minutes": 5, "limit": 25, "cash": 400},
	ROOF_KNIVES: {"title": "На острие", "summary": "Крыши · только BLADE", "arena": 7,
		"weapon": 7, "mode": FFA, "size": 6, "minutes": 3, "limit": 10, "single": true},
	PAIRS: {"title": "Пары", "summary": "Site B · 2×2 · один основной", "arena": 4,
		"mode": TEAMS, "size": 2, "minutes": 5, "limit": 25, "cash": 150, "single_primary": true},
	WARMUP: {"title": "Разминка", "summary": "Mid · PULSE · до 20 за 3 минуты", "arena": 2,
		"weapon": 1, "mode": FFA, "size": 6, "minutes": 3, "limit": 20},
	TRIO: {"title": "Вечер втроём", "summary": "Mid · гонка по 1 убийству", "arena": 2,
		"weapon": 1, "mode": FFA, "size": 3, "minutes": 5, "limit": 6, "single": true, "race": 1, "min": 3},
	WEEKEND: {"title": "Выходной", "summary": "Full · 3×3 · 400 очков и боты", "arena": 0,
		"mode": TEAMS, "size": 3, "minutes": 10, "limit": 50, "cash": 400, "bots": true},
	WEEKEND_FIVE: {"title": "Выходной 5×5", "summary": "Full · 400 очков и боты", "arena": 0,
		"mode": TEAMS, "size": 5, "minutes": 10, "limit": 50, "cash": 400, "bots": true},
	SNIPER_PAIRS: {"title": "Снайперские пары", "summary": "Long · до 2×2 · только PIKE", "arena": 1,
		"weapon": 4, "mode": TEAMS, "size": 2, "minutes": 5, "limit": 10, "single": true},
	CHAMBER: {"title": "Один патрон", "summary": "Тоннели · 3 жизни · DART + нож", "arena": 3,
		"weapon": 5, "mode": FFA, "size": 4, "min": 2, "minutes": 3, "limit": 0},
	CHAMBER_MID: {"title": "Один патрон · 6", "summary": "Mid · 3 жизни · DART + нож", "arena": 2,
		"weapon": 5, "mode": FFA, "size": 6, "min": 2, "minutes": 3, "limit": 0},
	HEADS: {"title": "Только в голову", "summary": "Mid · PULSE · до 10", "arena": 2,
		"mode": FFA, "size": 6, "min": 2, "minutes": 5, "limit": 10, "weapon": 1, "single": true},
	PRECISION: {"title": "Один точный", "summary": "Mid · JUDGE · в голову", "arena": 2,
		"mode": FFA, "size": 6, "min": 2, "minutes": 5, "limit": 10, "weapon": 8, "single": true},
	MIRROR: {"title": "Зеркало", "summary": "Site B · смена каждые 30 с", "arena": 4,
		"mode": FFA, "size": 8, "min": 2, "minutes": 5, "limit": 25, "weapon": 1, "single": true},
	SURVIVAL: {"title": "Выживание", "summary": "Сектор Н · 1–5 вместе", "arena": 9,
		"mode": TEAMS, "size": 5, "minutes": 0, "limit": 0, "cash": 150, "single_primary": true},
	HUNT: {"title": "Охота за лидером", "summary": "3–8 · за лидера два очка", "arena": 5,
		"mode": FFA, "size": 8, "minutes": 5, "limit": 20, "cash": 150, "min": 3, "single_primary": true},
	RELAY: {"title": "Эстафета", "summary": "2×2 – 4×4 · два круга", "arena": 8,
		"mode": TEAMS, "size": 4, "min": 4, "minutes": 0, "limit": 2, "weapon": 1, "single": true},
	INFECTION: {"title": "Заражение", "summary": "Site B · 4–10 · продержитесь", "arena": 4,
		"mode": FFA, "size": 10, "min": 4, "minutes": 3, "limit": 0, "weapon": 1},
	INFECTED_BOTS: {"title": "Заражение с ИИ", "summary": "Site B · 1–6 · продержитесь", "arena": 4,
		"mode": FFA, "size": 6, "minutes": 3, "limit": 0, "weapon": 1, "bots": true},
	JUGGER: {"title": "Джаггернаут", "summary": "3–8 · удерживай RIVET", "arena": 6,
		"mode": FFA, "size": 8, "min": 3, "minutes": 5, "limit": 12, "weapon": 1},
	HEAVY_BOTS: {"title": "Джаггернаут с ИИ", "summary": "1–4 · тренировка", "arena": 6,
		"mode": FFA, "size": 4, "minutes": 5, "limit": 12, "weapon": 1, "bots": true},
	POINT: {"title": "Одна точка", "summary": "2–5 в команде · до 90", "arena": 6,
		"mode": TEAMS, "size": 3, "bots": true, "minutes": 5, "limit": 90, "cash": 400, "single_primary": true},
	MOVING: {"title": "Смена точки", "summary": "2–5 в команде · смена через 45 с", "arena": 8,
		"mode": TEAMS, "size": 3, "bots": true, "minutes": 5, "limit": 90, "cash": 400, "single_primary": true},
	FLAGS: {"title": "Захват флага", "summary": "3–5 в команде · три доставки", "arena": 9,
		"mode": TEAMS, "size": 4, "bots": true, "minutes": 8, "limit": 3, "cash": 400, "single_primary": true},
	PAYLOAD: {"title": "Сопровождение", "summary": "3×3 · три рубежа, две попытки", "arena": 5,
		"mode": TEAMS, "size": 3, "bots": true, "minutes": 3, "limit": 0, "weapon": 1},
	CHARGE_ONE: {"title": "Заряд на A", "summary": "2×2 · до четырёх побед", "arena": 5,
		"mode": TEAMS, "size": 2, "bots": true, "minutes": 0, "limit": 4, "cash": 0, "single_primary": true},
	CHARGE: {"title": "Заряд на A и B", "summary": "3×3 · две площадки", "arena": 0,
		"mode": TEAMS, "size": 3, "bots": true, "minutes": 0, "limit": 4, "cash": 0, "single_primary": true},
	CHARGE_FIVE: {"title": "Заряд на заводе", "summary": "4×4 или 5×5 · смена баз", "arena": 6,
		"mode": TEAMS, "size": 5, "bots": true, "minutes": 0, "limit": 4, "cash": 0, "single_primary": true},
	TOURNAMENT: {"title": "Турнир на вечер", "summary": "Long · 2–8 · финал до двух побед", "arena": 1,
		"mode": FFA, "size": 8, "min": 2, "weapon": 1, "single": true, "minutes": 0, "limit": 0},
	MISSION: {"title": "Второй контур", "summary": "The Spillway · вдвоём", "arena": 10,
		"mode": TEAMS, "size": 2, "min": 2, "minutes": 0, "limit": 0, "weapon": 1},
	ROYALE: {"title": "Королевская битва", "summary": "Full · 6–12 · одна жизнь", "arena": 0,
		"mode": FFA, "size": 12, "bots": true, "minutes": 2, "limit": 0, "weapon": 5, "single_primary": true},
	ESCAPE: {"title": "Побег с грузом", "summary": "Смена · 2×2 · вывезите кейс", "arena": 6,
		"mode": TEAMS, "size": 2, "bots": true, "minutes": 5, "limit": 1, "weapon": 1},
	BARRAGE: {"title": "Навесной огонь", "summary": "Крыши · HAMMER · до 6 за 3 минуты", "arena": 7,
		"weapon": 15, "mode": FFA, "size": 6, "bots": true, "minutes": 3, "limit": 6, "single": true}
}

static func presets() -> Array[int]:
	var result: Array[int] = [CLASSIC]
	for id: int in CARDS:
		result.append(id)
	return result

static func scenario(r: Dictionary) -> int:
	return r.get("scenario", CLASSIC)

static func arena(r: Dictionary) -> int:
	return r.get("arena", CARDS.get(scenario(r), {}).get("arena", 0))

static func set_arena(r: Dictionary, id: int) -> void:
	if id == CARDS.get(scenario(r), {}).get("arena", 0):
		r.erase("arena")
	else:
		r.arena = id

static func objective_arenas(id: int) -> Array:
	# All three positions on moving maps are separated from both bases.
	match id:
		FLAGS: return [0, 6, 8, 9]
		POINT: return [4, 5, 6, 8, 9]
		MOVING: return [6, 8, 9]
	return []

static func arena_title(id: int) -> String:
	if id == CARDS[MISSION].arena:
		return "The Spillway"
	return Options.ARENAS[id] if id >= 0 and id < Options.ARENAS.size() else ""

static func arena_capacity(id: int) -> int:
	return Options.capacity(id)

static func poll_arenas(rules: Dictionary) -> Array[int]:
	var result: Array[int] = []
	if "poll" not in OPTIONS or (scenario(rules) and objective_arenas(scenario(rules)).is_empty()):
		return result
	var trial := rules.duplicate()
	for id in Options.ARENAS.size():
		set_arena(trial, id)
		if valid(trial):
			result.append(id)
	return result

static func training(r: Dictionary) -> bool:
	return r.get("arsenal", 0) == 3

static func jugger(r: Dictionary) -> bool:
	return scenario(r) in [JUGGER, HEAVY_BOTS]

static func infection(r: Dictionary) -> bool:
	return scenario(r) in [INFECTION, INFECTED_BOTS]

static func group_mask(r: Dictionary) -> int:
	if jugger(r):
		return Options.Guns.STARTER_MASK | (1 << (Options.Guns.RIVET - 1)) | 1
	if infection(r):
		return Options.Guns.STARTER_MASK | Options.Guns.BLADE_MASK | 1
	if r.get("arsenal", 0) != 2:
		return 0
	return r.get("allowed_mask", Options.Guns.GROUP_MASK) & Options.Guns.GROUP_MASK

static func available(r: Dictionary) -> int:
	var group := group_mask(r)
	return Options.Guns.SHOP_MASK if not group else group & Options.Guns.SHOP_MASK

static func starter(r: Dictionary) -> int:
	var guns := group_mask(r)
	if not guns or guns & Options.Guns.STARTER_MASK:
		return Options.Guns.PISTOL
	var lowest := 0
	for id in range(1, Options.Guns.WEAPON_COUNT + 1):
		if not (guns & (1 << (id - 1))):
			continue
		if id == Options.Guns.BLADE:
			continue
		if not lowest or Options.Guns.price(id) < Options.Guns.price(lowest):
			lowest = id
	return lowest if lowest else Options.Guns.BLADE

static func fixed_weapon(r: Dictionary) -> int:
	if r.get("arsenal", 0) == 1:
		return r.get("kit", 1)
	return CARDS.get(scenario(r), {}).get("weapon", 0)

const LIVES := 3

static func heads(r: Dictionary) -> bool:
	return scenario(r) in [HEADS, PRECISION] or r.get("headshots", false)

static func chamber(r: Dictionary) -> bool:
	return scenario(r) in [CHAMBER, CHAMBER_MID]

static func race_step(r: Dictionary) -> int:
	return CARDS.get(scenario(r), {}).get("race", 0)

static func single_weapon(r: Dictionary) -> bool:
	return r.get("arsenal", 0) == 1 or CARDS.get(scenario(r), {}).get("single", false)

static func swap_sides(r: Dictionary) -> bool:
	if scenario(r) in [LONG_DUEL, SNIPERS, SNIPER_PAIRS]:
		return true
	# The three-match pairs rotation already changes the teams itself.
	return scenario(r) == CLASSIC and r.mode == TEAMS and r.get("series", 0) in [2, 3] \
			and arena(r) >= CARDS[TERMINAL_BRAWL].arena

static func minimum(r: Dictionary) -> int:
	return CARDS.get(scenario(r), {}).get("min", 1)

static func single_primary(r: Dictionary) -> bool:
	return CARDS.get(scenario(r), {}).get("single_primary", r.get("single_primary", false))

static func shop_enabled(r: Dictionary) -> bool:
	return fixed_weapon(r) == 0

static func title(id: int) -> String:
	return CARDS.get(id, {}).get("title", "Обычный бой")

static func summary(id: int) -> String:
	return CARDS.get(id, {}).get("summary", "Full · Магазин")

static func preset(id: int) -> Dictionary:
	if id == CLASSIC:
		return defaults()
	if not CARDS.has(id):
		return {}
	var spec: Dictionary = CARDS[id]
	return {"mode": spec.mode, "size": spec.size, "bots": spec.get("bots", false),
		"minutes": spec.minutes, "limit": spec.limit, "cash": spec.get("cash", 0), "scenario": id}

static func defaults() -> Dictionary:
	return {"mode": TEAMS, "size": 3, "bots": true, "minutes": 5, "limit": 25, "cash": 0}

static func squad_sizes(id: int) -> Array:
	match id:
		POINT, MOVING: return [2, 3, 4, 5]
		FLAGS: return [3, 4, 5]
		CHARGE_FIVE: return [4, 5]
		ROYALE: return [6, 7, 8, 9, 10, 11, 12]
	return []

static func sizes(mode: int) -> Array:
	return TEAM_SIZES if mode == TEAMS else FFA_SIZES

static func valid(r: Dictionary) -> bool:
	if r.has("scenario"):
		if not (r.scenario is int) or not CARDS.has(r.scenario) or r.size() != 7 + int(r.has("arena")):
			return false
		for key: String in ["mode", "size", "minutes", "limit", "cash"]:
			if not (r.get(key) is int):
				return false
		var expected := preset(r.scenario)
		if r.has("arena"):
			if not r.arena is int or r.arena not in objective_arenas(r.scenario) or r.arena == arena(expected):
				return false
			expected.arena = r.arena
		if r.size in squad_sizes(r.scenario):
			expected.size = r.size
			if capacity(expected) > arena_capacity(arena(expected)):
				return false
		return r.get("bots") is bool and r == expected
	if r.size() < 6 or not (r.get("bots") is bool):
		return false
	for key in ["mode", "size", "minutes", "limit", "cash"]:
		if not (r.get(key) is int):
			return false
	return r.mode in [TEAMS, FFA] and r.size in sizes(r.mode) and (r.mode == TEAMS or not r.bots) \
			and r.minutes in MINUTES and r.limit in LIMITS and (r.minutes + r.limit > 0) and r.cash in CASH \
			and Options.valid(r, OPTIONS, capacity(r))

static func charge(r: Dictionary) -> bool:
	return scenario(r) in [CHARGE_ONE, CHARGE, CHARGE_FIVE]

static func attack(state: Dictionary) -> int:
	# Sides switch after the third round. A result screen still refers
	# to the round that has just been decided.
	var rounds: int = state.red + state.yellow
	if state.get("objective", {}).get("stage") == 5:
		rounds -= 1
	return int(rounds >= 3)

static func co_op(r: Dictionary) -> bool:
	return scenario(r) in [SURVIVAL, MISSION]

static func capacity(r: Dictionary) -> int:
	if co_op(r):
		return r.size
	return r.size * (2 if r.mode == TEAMS else 1)

static func clean(value: String) -> String:
	var name := ""
	for i in mini(value.length(), 96):
		var c := value.unicode_at(i)
		if (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) \
				or (c >= 1040 and c <= 1103) or c in [1025, 1105, 45, 95] \
				or (c == 32 and not name.is_empty() and not name.ends_with(" ")):
			name += value[i]
			if name.length() == MAX_NAME:
				break
	return name.strip_edges()

static func player(state: Dictionary, id: int) -> Dictionary:
	if id > 0:
		for row: Dictionary in state.get("players", []):
			if row.id == id:
				return row
	return {}

static func by_slot(state: Dictionary, slot: int) -> Dictionary:
	for row: Dictionary in state.get("players", []):
		if row.slot == slot:
			return row
	return {}

static func clock(seconds: int) -> String:
	return "%02d:%02d" % [seconds / 60, seconds % 60]
