extends RefCounted
## Client-side payload rates and gaps in sequenced snapshots. ENet's reliable
## packet-loss statistic would not account for missing unreliable snapshots.
const Wire = preload("res://logic/net_wire.gd")
const WINDOW_MS := 1000
var incoming := 0
var outgoing := 0
var _start := 0
var _last_time := 0
var _last_tick := 0
var _received := 0
var _missing := 0
var _peak := 0.0
var _down := 0.0
var _up := 0.0
var _correction := 0.0
var _loss := 0.0
var _jitter := 0.0

func snapshot(tick: int, now: int) -> void:
	if _start == 0:
		_start = now
	if _last_tick > 0 and tick > _last_tick:
		var elapsed := tick - _last_tick
		_missing += maxi(0, floori(float(elapsed) / Wire.STATE_TICKS) - 1)
		var deviation := absf(now - _last_time - elapsed * 1000.0 / Wire.HZ)
		_jitter += (deviation - _jitter) / 16.0
	_received += 1
	_last_time = now
	_last_tick = tick
	if now - _start >= WINDOW_MS:
		var scale := 1000.0 / (now - _start)
		_down = incoming * scale
		_up = outgoing * scale
		_loss = 100.0 * _missing / (_missing + _received)
		_correction = _peak
		incoming = 0
		outgoing = 0
		_peak = 0
		_start = now
		_received = 0
		_missing = 0

func correction(offset: Vector3) -> void:
	_peak = maxf(_peak, offset.length() * 100.0)

func read(rtt_ms: float) -> Dictionary:
	return {"rtt_ms": rtt_ms, "jitter_ms": _jitter, "loss_pct": _loss,
		"down_bps": _down, "up_bps": _up, "correction_cm": _correction}
