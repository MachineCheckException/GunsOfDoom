extends RefCounted
## Client suggestions only. The server independently chooses an eligible
## patient or site from the player's actual pose and line of sight.
const Rules = preload("res://logic/party_rules.gd")
const Charge = preload("res://logic/charge_match.gd")
const Rescue = preload("res://logic/survival_match.gd")
const Story = preload("res://logic/mission_match.gd")
const HZ := int(preload("res://logic/net_wire.gd").HZ)

static func prompt(run, action) -> bool:
	var state: Dictionary = run.arena.room_state
	var status: Dictionary = state.get("objective", {})
	if run.local_slot < 0 or status.is_empty():
		return false
	if Rules.charge(state.rules):
		return _charge(run, action, state, status)
	if Rules.scenario(state.rules) == Rules.MISSION:
		return _breaker(run, action, status)
	if Rules.co_op(state.rules) and status.get("wounded", 0):
		return _rescue(run, action, state, status)
	return false

static func _breaker(run, action, status: Dictionary) -> bool:
	var points: Array = status.get("marks", [])
	if status.get("stage", -1) != Story.Stage.RELAY or points.size() != 2 or status.get("frozen", 0) \
			or run.runner.reload_ticks or run.runner.mantle.remaining or run.runner.hp <= 0:
		return false
	for i in 2:
		var at: Vector3 = points[i]
		if absf(run.runner.position.y - at.y) > .4 or run.runner.position.distance_squared_to(at) > Story.REACH ** 2:
			continue
		var ray := PhysicsRayQueryParameters3D.create(run.runner.eye(), at + Vector3.UP * .9, run.runner.collision_mask)
		if not run.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var hint := "Вместе  ·  держите 2 с" if not action.held or status.progress else "Ждём второй пульт"
		action.present(&"objective", 200 + i, "Пульт %d" % (i + 1), hint, float(status.progress) / Story.SYNC)
		return true
	return false

static func _charge(run, action, state: Dictionary, status: Dictionary) -> bool:
	var marks: Array = status.get("marks", [])
	if marks.size() < 2 or run.runner.reload_ticks or run.runner.mantle.remaining or run.local_team < 0:
		return false
	var stage: int = status.get("stage", -1)
	var attack: bool = run.local_team == Rules.attack(state)
	var alarm := stage in [Charge.Phase.ARMED, Charge.Phase.DEFUSE]
	if alarm:
		if attack or marks.size() < 3 or (stage == Charge.Phase.DEFUSE and status.star != run.local_slot):
			return false
	elif not attack or stage not in [Charge.Phase.FIGHT, Charge.Phase.PLANT] or status.carrier != run.local_slot:
		return false
	var radius := Charge.DEFUSE_REACH if alarm else Charge.SITE_REACH
	var progress := 0.0
	if action.held and status.get("total", 0) > 0:
		progress = float(status.progress) / status.total
	for n in ([2] if alarm else ([0] if Rules.scenario(state.rules) == Rules.CHARGE_ONE else [0, 1])):
		var at: Vector3 = marks[n]
		if absf(run.runner.position.y - at.y) > 1.2 or run.runner.position.distance_squared_to(at) > radius * radius:
			continue
		var ray := PhysicsRayQueryParameters3D.create(run.runner.eye(), at + Vector3.UP * 0.55, run.runner.collision_mask)
		if not run.get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
			continue
		var title := "Обезвредить" if alarm else ("Установить на A" if n == 0 else "Установить на B")
		action.present(&"objective", 100 + n, title, "Удерживайте 5 с" if alarm else "Удерживайте 3 с", progress)
		return true
	return false

static func _rescue(run, action, state: Dictionary, status: Dictionary) -> bool:
	var remaining: int = maxi(0, status.until - run.arena._server_tick)
	var fraction: float = float(status.progress) / Rescue.HELP if action.held else 0.0
	if status.wounded & (1 << run.local_slot):
		if state.players.size() == 1:
			action.present(&"objective", run.local_slot, "Подняться", "Удерживайте 2,5 с", fraction)
			return remaining > 0
		return false
	var which := -1
	var closest := Rescue.REACH * Rescue.REACH
	for p: Dictionary in run.peers:
		if not (status.wounded & (1 << p.slot)):
			continue
		var distance: float = run.runner.position.distance_squared_to(p.position)
		if distance > closest:
			continue
		var query := PhysicsRayQueryParameters3D.create(run.runner.eye(), p.position + Vector3.UP * 0.72, run.runner.collision_mask)
		if run.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
			closest = distance
			which = p.slot
	if which < 0:
		return false
	action.present(&"objective", which, "Поднять", Rules.by_slot(state, which).get("name", "").left(12), fraction)
	return true
