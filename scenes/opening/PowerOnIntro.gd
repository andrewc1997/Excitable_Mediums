extends Control
## Opening prologue. Visual-only signal, independent of the puzzle simulator.
## Add as a full-screen overlay above the existing game background.
signal finished
## Emitted once the reveal and opening fade are both complete.
signal bright_hold_started

const RingScript = preload("res://scripts/opening/NodeIntroductionPulse.gd")
const MaskShader = preload("res://shader/PowerOnMask.gdshader")

enum Phase { PREPARED, DORMANT, TRAVELLING, ARRIVAL, POWER_ON, FINISHED, BRIGHT_HOLD }
@export var auto_start: bool = false
@export_group("Timing")
@export_range(0.0, 5.0, 0.05) var initial_darkness: float = 0.8
@export_range(0.0, 5.0, 0.05) var prompt_fade_seconds: float = 0.8
@export_range(0.1, 5.0, 0.05) var hold_seconds: float = 1.5
@export_range(0.1, 10.0, 0.05) var travel_seconds: float = 3.0
@export_range(0.0, 3.0, 0.05) var arrival_seconds: float = 0.4
@export_range(0.1, 15.0, 0.1) var power_on_seconds: float = 4.0
@export_range(0.0, 5.0, 0.05) var prompt_fade_out_seconds: float = 0.4
@export_range(0.0, 15.0, 0.05) var opening_fade_seconds: float = 2.8
@export_range(0.0, 10.0, 0.05) var post_power_on_seconds: float = 3.0
@export_group("Introduction Pulse")
# Actual time between new rings, independent of their lifetime.
@export_range(0.05, 8.0, 0.05) var pulse_interval: float = 0.7
@export_range(0, 1000, 1) var pulse_limit: int = 0
@export_range(0.05, 15.0, 0.05) var pulse_fade_seconds: float = 1.35
@export var pulse_end_radius: float = 52.0
@export var pulse_ring_width: float = 1.6
@export var pulse_on_hover: bool = true
@export_group("Appearance")
@export_range(1, 8, 1) var grid_intervals: int = 3
@export var grid_interval_pixels: float = 100.0
@export var node_radius: float = 8.0
@export var hit_radius: float = 30.0
@export var signal_color: Color = Color(0.22, 0.66, 1.0)
@export_range(0.05, 1.0, 0.01) var trail_fraction: float = 0.42
@export var prompt_text: String = "Press and hold"
@export_group("Begin Node Outline")
@export_range(0.5, 10.0, 0.1) var outline_width: float = 2.0
@export_range(0.0, 1.0, 0.01) var outline_opacity: float = 0.30
@export_range(0.0, 1.0, 0.01) var hover_outline_opacity: float = 0.95
@export_range(0.0, 2.0, 0.01) var hover_fade_seconds: float = 0.16

var _phase: Phase = Phase.PREPARED
var _elapsed: float = 0.0
var _charge: float = 0.0
var _charge_visual: float = 0.0
var _pressed: bool = false
var _hover_amount: float = 0.0
var _was_hovered: bool = false
var _reveal: float = 0.0
var _begin: Vector2 = Vector2.ZERO
var _goal: Vector2 = Vector2.ZERO
var _scale: float = 1.0
var _mask: ColorRect
var _mask_material: ShaderMaterial
var _ring: Node2D
var _prompt: Label

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_mask = ColorRect.new()
	_mask.name = "Blackout"
	_mask.color = Color.BLACK
	_mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mask.show_behind_parent = true
	_mask_material = ShaderMaterial.new()
	_mask_material.shader = MaskShader
	_mask.material = _mask_material
	add_child(_mask)
	_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ring = RingScript.new()
	_ring.name = "IntroductionPulse"
	_ring.set("active", false)
	# One ring per interval; fade time controls any overlap.
	_ring.set("ring_count", 1)
	_ring.set("interval", pulse_interval)
	_ring.set("pulse_limit", pulse_limit)
	_ring.set("fade_seconds", pulse_fade_seconds)
	_ring.set("start_radius", node_radius + 1.0)
	_ring.set("end_radius", pulse_end_radius)
	_ring.set("ring_width", pulse_ring_width)
	var ring_tint: Color = signal_color
	ring_tint.a *= 0.72
	_ring.set("pulse_color", ring_tint)
	add_child(_ring)
	_prompt = Label.new()
	_prompt.name = "Instruction"
	_prompt.text = prompt_text
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.add_theme_color_override("font_color", Color(0.83, 0.90, 0.96))
	add_child(_prompt)
	_prompt.anchor_left = 0.05
	_prompt.anchor_right = 0.95
	_prompt.anchor_top = 0.075
	_prompt.anchor_bottom = 0.19
	_prompt.modulate.a = 0.0
	resized.connect(_update_layout)
	_update_layout()
	set_process(false)
	if auto_start:
		start()

func start() -> void:
	_phase = Phase.DORMANT
	_elapsed = 0.0
	_charge = 0.0
	_charge_visual = 0.0
	_pressed = false
	_hover_amount = 0.0
	_was_hovered = false
	_reveal = 0.0
	_mask.show()
	_mask_material.set_shader_parameter("progress", 0.0)
	_prompt.modulate.a = 0.0
	_ring.set("active", false)
	show()
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)
	queue_redraw()

func _update_layout() -> void:
	_scale = maxf(0.1, minf(size.x / 1280.0, size.y / 720.0))
	var length: float = minf(float(grid_intervals) * grid_interval_pixels * _scale, size.x * 0.74)
	var center := Vector2(size.x * 0.5, size.y * 0.52)
	_begin = center - Vector2(length * 0.5, 0.0)
	_goal = center + Vector2(length * 0.5, 0.0)
	if is_instance_valid(_ring):
		_ring.position = _begin
		_ring.scale = Vector2.ONE * _scale
	if is_instance_valid(_prompt):
		_prompt.add_theme_font_size_override("font_size", maxi(14, roundi(27.0 * _scale)))
	if is_instance_valid(_mask_material) and size.y > 0.0 and size.x > 0.0:
		_mask_material.set_shader_parameter("aspect", size.x / size.y)
		_mask_material.set_shader_parameter("origin_uv", _goal / size)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if _phase == Phase.DORMANT and _elapsed >= initial_darkness:
			if event.pressed:
				_pressed = event.position.distance_to(_begin) <= hit_radius * _scale
			else:
				_pressed = false
		accept_event()

func _process(delta: float) -> void:
	_elapsed += delta
	# A fully powered-up scene needs no blackout shader or opening redraws.
	if _phase == Phase.BRIGHT_HOLD:
		if _elapsed >= maxf(post_power_on_seconds, 0.0):
			_finish_opening()
		return
	if _phase != Phase.DORMANT and _phase != Phase.PREPARED:
		if prompt_fade_out_seconds <= 0.0:
			_prompt.modulate.a = 0.0
		else:
			_prompt.modulate.a = move_toward(_prompt.modulate.a, 0.0, delta / prompt_fade_out_seconds)
	var hovered: bool = _phase == Phase.DORMANT and _elapsed >= initial_darkness and get_local_mouse_position().distance_to(_begin) <= hit_radius * _scale
	var hover_entered: bool = hovered and not _was_hovered
	_was_hovered = hovered
	var hover_target: float = 1.0 if hovered else 0.0
	var hover_blend: float = 1.0 if hover_fade_seconds <= 0.0 else 1.0 - exp(-3.0 * delta / maxf(hover_fade_seconds, 0.001))
	_hover_amount = lerpf(_hover_amount, hover_target, hover_blend)
	match _phase:
		Phase.DORMANT:
			if _elapsed < initial_darkness:
				return
			if not bool(_ring.get("active")):
				_ring.call("restart")
			if pulse_on_hover and hover_entered:
				_ring.call("emit_once")
			_prompt.modulate.a = smoothstep(0.0, 1.0, clampf((_elapsed - initial_darkness) / maxf(prompt_fade_seconds, 0.001), 0.0, 1.0))
			if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or get_local_mouse_position().distance_to(_begin) > hit_radius * _scale:
				_pressed = false
			if _pressed:
				_charge = minf(1.0, _charge + delta / maxf(hold_seconds, 0.1))
			else:
				_charge = 0.0
			# The real hold must be uninterrupted; only the visual charge drains.
			_charge_visual = _charge if _pressed else move_toward(_charge_visual, 0.0, delta * 4.0)
			if _charge >= 1.0:
				_phase = Phase.TRAVELLING
				_elapsed = 0.0
				_pressed = false
				_ring.set("active", false)
		Phase.TRAVELLING:
			if _elapsed >= maxf(travel_seconds, 0.1):
				_phase = Phase.ARRIVAL
				_elapsed = 0.0
		Phase.ARRIVAL:
			if _elapsed >= arrival_seconds:
				_phase = Phase.POWER_ON
				_elapsed = 0.0
		Phase.POWER_ON:
			if _reveal < 1.0:
				_reveal = clampf(_elapsed / maxf(power_on_seconds, 0.1), 0.0, 1.0)
				_mask_material.set_shader_parameter("progress", smoothstep(0.0, 1.0, _reveal))
				if _reveal >= 1.0:
					_mask.hide()
			if _elapsed >= maxf(power_on_seconds, opening_fade_seconds):
				_phase = Phase.BRIGHT_HOLD
				_elapsed = 0.0
				_mask.hide()
				_prompt.modulate.a = 0.0
				_ring.set("active", false)
				queue_redraw()
				bright_hold_started.emit()
				if post_power_on_seconds <= 0.0:
					_finish_opening()
				return
	queue_redraw()

func _finish_opening() -> void:
	_phase = Phase.FINISHED
	set_process(false)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()
	finished.emit()

func _draw() -> void:
	if _phase == Phase.PREPARED or _phase == Phase.FINISHED or _phase == Phase.BRIGHT_HOLD:
		return
	if _phase == Phase.DORMANT and _elapsed < initial_darkness:
		return
	var visibility_amount: float = 1.0
	if _phase == Phase.POWER_ON:
		visibility_amount = 0.0 if opening_fade_seconds <= 0.0 else 1.0 - smoothstep(0.0, 1.0, clampf(_elapsed / opening_fade_seconds, 0.0, 1.0))
	if visibility_amount <= 0.0:
		return
	var r: float = node_radius * _scale
	var outline: Color = signal_color
	outline.a = lerpf(outline_opacity, hover_outline_opacity, _hover_amount) * visibility_amount
	draw_arc(_begin, r, 0.0, TAU, 96, outline, outline_width * _scale, true)
	if _phase == Phase.DORMANT:
		if _charge_visual > 0.0:
			var arc_color: Color = signal_color
			arc_color.a = 0.95
			draw_arc(_begin, r + 8.0 * _scale, -PI * 0.5, -PI * 0.5 + TAU * _charge_visual, 96, arc_color, 2.0 * _scale, true)
		return
	var bridge_color: Color = signal_color
	bridge_color.a = 0.15 * visibility_amount
	draw_line(_begin, _goal, bridge_color, 1.7 * _scale, true)
	var goal_color: Color = signal_color
	goal_color.a = 0.25 * visibility_amount
	draw_arc(_goal, r, 0.0, TAU, 64, goal_color, 1.5 * _scale, true)
	if _phase == Phase.TRAVELLING:
		_draw_signal(clampf(_elapsed / maxf(travel_seconds, 0.1), 0.0, 1.0), visibility_amount)
	else:
		var impact: float = 1.0 - clampf(_elapsed / maxf(arrival_seconds, 0.1), 0.0, 1.0) if _phase == Phase.ARRIVAL else 0.0
		if _phase == Phase.ARRIVAL:
			_draw_signal(1.0 + trail_fraction * (1.0 - impact), visibility_amount)
		_draw_glow(_goal, r * 1.12, 0.8 + impact, visibility_amount)
		var flash: Color = signal_color
		flash.a = impact * 0.55
		if impact > 0.0:
			draw_arc(_goal, r + (1.0 - impact) * 55.0 * _scale, 0.0, TAU, 96, flash, 2.0 * _scale, true)

func _draw_glow(at: Vector2, radius: float, intensity: float, alpha: float) -> void:
	for i in range(7, 0, -1):
		var halo: Color = signal_color
		halo.a = 0.025 * intensity * alpha
		draw_circle(at, radius + float(i) * 2.7 * _scale, halo)
	var core: Color = signal_color.lerp(Color(0.85, 0.95, 1.0), clampf(intensity - 0.5, 0.0, 0.7))
	core.a = alpha
	draw_circle(at, radius, core)

func _draw_signal(progress: float, alpha: float) -> void:
	var tail_start: float = clampf(progress - trail_fraction, 0.0, 1.0)
	var tail_end: float = minf(progress, 1.0)
	# Two gradient polylines replace 96 individual line submissions per frame.
	if tail_end > tail_start:
		var points := PackedVector2Array()
		var core_colors := PackedColorArray()
		var halo_colors := PackedColorArray()
		for i in range(49):
			var p: float = lerpf(tail_start, tail_end, float(i) / 48.0)
			var strength: float = clampf(1.0 - (progress - p) / maxf(trail_fraction, 0.001), 0.0, 1.0)
			var tint: Color = signal_color
			tint.a = pow(strength, 1.5) * alpha
			points.append(_begin.lerp(_goal, p))
			core_colors.append(tint)
			var halo: Color = tint
			halo.a *= 0.16
			halo_colors.append(halo)
		draw_polyline_colors(points, halo_colors, 10.0 * _scale, true)
		draw_polyline_colors(points, core_colors, 3.0 * _scale, true)
	if progress <= 1.0:
		_draw_glow(_begin.lerp(_goal, progress), 3.2 * _scale, 1.1, alpha)
