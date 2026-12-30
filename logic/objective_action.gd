extends RefCounted
## Client suggestions only. The server independently chooses an eligible
## patient or site from the player's actual pose and line of sight.
const Rules = preload("res://logic/party_rules.gd")
const Rescue = preload("res://logic/survival_match.gd")
const HZ := int(preload("res://logic/net_wire.gd").HZ)

static func prompt(run, action) -> bool:
	var state: Dictionary = run.arena.room_state
	var status: Dictionary = state.get("objective", {})
	if run.local_slot < 0 or status.is_empty():
		return false
	if Rules.co_op(state.rules) and status.get("wounded", 0):
		return _rescue(run, action, state, status)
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
