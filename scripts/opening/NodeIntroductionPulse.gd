extends Node2D
## Reusable, purely visual introduction marker. Does not launch a puzzle signal.

@export var active: bool = true:
	set(value):
		active = value
		if not active:
			_extra_pulses.clear()
		if is_inside_tree():
			set_process(active)
			queue_redraw()
@export var pulse_color: Color = Color(0.20, 0.62, 1.0, 0.72)
@export_range(0.2, 8.0, 0.05) var interval: float = 1.35
# Interval is the original cycle length. ring_count rings are emitted per cycle.
@export_range(1, 5, 1) var ring_count: int = 2
@export_range(0, 1000, 1) var pulse_limit: int = 0 # 0 = continuous
@export_range(0.0, 15.0, 0.05) var fade_seconds: float = 0.0 # 0 = use interval
@export var start_radius: float = 9.0
@export var end_radius: float = 52.0
@export var ring_width: float = 1.6
var _clock: float = 0.0
var _extra_pulses: Array[float] = []

func _ready() -> void:
	set_process(active)
	queue_redraw()

func restart() -> void:
	_clock = 0.0
	_extra_pulses.clear()
	active = true

# Emit a separate ring without restarting or consuming the scheduled burst.
func emit_once() -> void:
	if not active:
		return
	_extra_pulses.append(0.0)
	set_process(true)
	queue_redraw()

func _spacing() -> float:
	return maxf(interval, 0.05) / float(maxi(1, ring_count))

func _lifetime() -> float:
	return maxf(fade_seconds if fade_seconds > 0.0 else interval, 0.05)

func _process(delta: float) -> void:
	_clock += delta
	for i in range(_extra_pulses.size() - 1, -1, -1):
		_extra_pulses[i] += delta
		if _extra_pulses[i] >= _lifetime():
			_extra_pulses.remove_at(i)
	if pulse_limit > 0:
		var end_time: float = float(pulse_limit - 1) * _spacing() + _lifetime()
		if _clock >= end_time and _extra_pulses.is_empty():
			# Leave active true so the opening does not restart a finite burst.
			# restart() explicitly starts another burst when requested.
			set_process(false)
	queue_redraw()

func _draw() -> void:
	if not active:
		return
	var spacing: float = _spacing()
	var lifetime: float = _lifetime()
	var first: int = maxi(0, floori((_clock - lifetime) / spacing) + 1)
	var last: int = floori(_clock / spacing)
	if pulse_limit > 0:
		last = mini(last, pulse_limit - 1)
	for i in range(first, last + 1):
		var phase: float = clampf((_clock - float(i) * spacing) / lifetime, 0.0, 1.0)
		_draw_ring(phase)
	for age in _extra_pulses:
		_draw_ring(clampf(age / lifetime, 0.0, 1.0))

func _draw_ring(phase: float) -> void:
	var radius: float = lerpf(start_radius, end_radius, phase)
	var tint: Color = pulse_color
	# Fade in briefly, then disappear as the ring travels outward.
	tint.a *= smoothstep(0.0, 0.12, phase) * pow(1.0 - phase, 1.6)
	var halo: Color = tint
	halo.a *= 0.18
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, halo, ring_width * 3.0, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, tint, ring_width, true)
