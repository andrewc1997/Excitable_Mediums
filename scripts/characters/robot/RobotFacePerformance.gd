extends Control
## Add as a full-rect Control child of the existing FaceDisplay.
## One consistent face renderer, including Auto. FaceDisplay still owns visibility.

@export var show_eyebrows: bool = true
@export_range(1, 4, 1) var default_eyebrow_height: int = 2
@export var automatic_playful_eyebrows: bool = true
@export var automatic_blink: bool = true
@export var blink_interval: Vector2 = Vector2(3.0, 7.0)
@export var allow_idle_actions_during_story: bool = false
@export var idle_eyebrow_interval: Vector2 = Vector2(7.0, 15.0)
@export var default_face_colour: Color = Color("8dec54")
@export var angry_face_colour: Color = Color("ff403b")
@export var confused_face_colour: Color = Color("ffd05c")
@export var black_level: Color = Color.BLACK
@export_range(5.0, 30.0, 1.0) var animation_fps: float = 18.0

@export_group("Animated Expressions")

@export_range(0.6, 6.0, 0.05) var snore_cycle_seconds: float = 1.8
@export_range(-4, 4, 1) var snore_mouth_offset: int = 2
@export var snore_z_colour: Color = Color("9beaff")
@export_range(0.05, 2.0, 0.05) var wake_seconds: float = 0.35
@export var snore_z_lifetime: float = 2.4
@export var snore_z_lifetime_random: float = 0.35
@export var snore_z_vertical_min: float = 13.0
@export var snore_z_vertical_max: float = 18.0
@export var snore_z_horizontal_jitter: float = 0.8
@export var snore_z_side_drift: float = 1.2
@export var snore_z_sway_min: float = 0.3
@export var snore_z_sway_max: float = 1.1
@export var snore_z_sway_speed_min: float = 2.5
@export var snore_z_sway_speed_max: float = 5.0

@export var animate_angry: bool = true
@export_range(0.4, 8.0, 0.05) var angry_cycle_seconds: float = 1.45
@export_range(0.0, 5.0, 0.05) var angry_initial_delay: float = 0.75

@export var sad_tears: bool = true
@export var tear_initial_delay: Vector2 = Vector2(1.4, 2.2)
@export var tear_interval_min: float = 1.25
@export var tear_interval_max: float = 2.20
@export var tear_lifetime_min: float = 1.30
@export var tear_lifetime_max: float = 2.10
@export var tear_fall_distance_min: float = 9.0
@export var tear_fall_distance_max: float = 15.0
@export var tear_side_drift: float = 0.9

@export var sad_lip_quiver_amount: int = 1
@export var sad_lip_quiver_speed: float = 7.5
@export var sad_lip_quiver_delay: float = 0.6
@export var tear_colour: Color = Color("72dbff")

const GRID := Vector2(32.0, 24.0)
const FACES := ["auto", "neutral", "happy", "excited", "angry", "sad", "confused", "playful", "surprised", "sleepy", "wink", "thinking", "snoring"]
const COLOURS := ["default", "green", "red", "amber", "cyan", "purple", "white"]
var _face: String = "auto"
var _colour: String = "default"
var _mood: String = "normal"
var _speaking: bool = false
var _positions: Dictionary = {"left": Vector2.ZERO, "right": Vector2.ZERO, "mouth": Vector2.ZERO}
var _position_tracks: Dictionary = {}
var _effect: String = ""
var _effect_left: float = 0.0
var _effect_duration: float = 0.0
var _effect_height: int = 2
var _brow_lift: int = 0
var _idle_left: float = 8.0
var _clock: float = 0.0
var _draw_elapsed: float = 0.0
var _dirty: bool = true
var _scripted: bool = false
var _blink_left: float = 4.0
var _snore_active: bool = false
var _was_snoring_face: bool = false
var _snore_clock: float = 0.0
var _last_expression: String = ""
var _expression_clock: float = 0.0
var _wake_left: float = 0.0
var _sad_active: bool = false
var _tear_next: float = 0.0
var _tear_side: int = 0
var _zs: Array[Dictionary] = []
var _tears: Array[Dictionary] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	_idle_left = _random_idle_interval()
	queue_redraw()

func set_face_context(mood: String, speaking: bool) -> void:
	if mood != _mood or speaking != _speaking:
		_mood = mood
		_speaking = speaking
		_dirty = true

func set_story_face(expression: String, colour: String = "default") -> void:
	if expression not in FACES:
		expression = "auto"
	if colour not in COLOURS:
		colour = "default"
	if _face != expression or _colour != colour:
		_face = expression
		_colour = colour
		_dirty = true

func set_scripted_face(value: bool) -> void:
	if value and not _scripted:
		start_story_face_action("", 0.0)
	_scripted = value

# Left/right mean the left/right eye as viewed on the display.
# Old calls without a side still move both eyes together.
func set_story_eyes(x: float, y: float, seconds: float = 0.3, side: String = "both") -> void:
	var goal := Vector2(clampf(x, -5.0, 5.0), clampf(y, -3.0, 3.0))
	if side in ["left", "both"]:
		_set_feature_position("left", goal, seconds)
	if side in ["right", "both"]:
		_set_feature_position("right", goal, seconds)

func set_story_mouth(x: float, y: float, seconds: float = 0.3) -> void:
	_set_feature_position("mouth", Vector2(clampf(x, -5.0, 5.0), clampf(y, -3.0, 3.0)), seconds)

func _set_feature_position(feature: String, goal: Vector2, seconds: float) -> void:
	var current: Vector2 = _positions[feature]
	if seconds <= 0.0:
		_position_tracks.erase(feature)
		if not current.is_equal_approx(goal):
			_positions[feature] = goal
			_dirty = true
		return
	if _position_tracks.has(feature):
		var existing: Dictionary = _position_tracks[feature]
		var previous_goal: Vector2 = existing["goal"]
		if previous_goal.is_equal_approx(goal) and is_equal_approx(float(existing["duration"]), seconds):
			return
	elif current.is_equal_approx(goal):
		return
	_position_tracks[feature] = {"from": current, "goal": goal, "elapsed": 0.0, "duration": seconds}

func start_story_face_action(effect: String, seconds: float, height: int = -1) -> void:
	_effect = effect if effect in ["eyebrow_left", "eyebrow_right", "eyebrow_both", "wink_left", "wink_right", "blink"] else ""
	_effect_duration = maxf(seconds, 0.0) if not _effect.is_empty() else 0.0
	_effect_left = _effect_duration
	_effect_height = clampi(default_eyebrow_height if height < 0 else height, 1, 4)
	_brow_lift = 0
	_dirty = true

func clear_story_face() -> void:
	set_story_face("auto", "default")
	set_story_eyes(0.0, 0.0, 0.25)
	set_story_mouth(0.0, 0.0, 0.25)
	start_story_face_action("", 0.0)
	_idle_left = _random_idle_interval()
	_dirty = true

func _random_idle_interval() -> float:
	return randf_range(maxf(1.0, idle_eyebrow_interval.x), maxf(maxf(1.0, idle_eyebrow_interval.x), idle_eyebrow_interval.y))

func _expression() -> String:
	if _face != "auto":
		return _face
	if _mood == "angry":
		return "angry"
	if _mood == "excited":
		return "excited"
	return "neutral"

func _process(delta: float) -> void:
	_clock += delta
	for feature in _position_tracks.keys():
		var track: Dictionary = _position_tracks[feature]
		var current: Vector2 = _positions[feature]
		track["elapsed"] = float(track["elapsed"]) + delta
		var t: float = clampf(float(track["elapsed"]) / maxf(0.001, float(track["duration"])), 0.0, 1.0)
		var start: Vector2 = track["from"]
		var goal: Vector2 = track["goal"]
		var next: Vector2 = start.lerp(goal, t * t * (3.0 - 2.0 * t))
		_positions[feature] = next
		if current.round() != next.round():
			_dirty = true
		if t >= 1.0:
			_position_tracks.erase(feature)
	if _effect_left > 0.0:
		_effect_left = maxf(0.0, _effect_left - delta)
		if _effect.begins_with("eyebrow_"):
			# Rise, hold, lower: movement is quantized to actual display pixels.
			var progress: float = 1.0 - _effect_left / maxf(_effect_duration, 0.001)
			var blend: float = minf(clampf(progress / 0.35, 0.0, 1.0), clampf((1.0 - progress) / 0.35, 0.0, 1.0))
			var lift: int = roundi(float(_effect_height) * blend * blend * (3.0 - 2.0 * blend))
			if lift != _brow_lift:
				_brow_lift = lift
				_dirty = true
		if _effect_left <= 0.0:
			start_story_face_action("", 0.0)
	elif not _scripted or allow_idle_actions_during_story:
		if automatic_blink and _expression() not in ["confused", "sleepy", "snoring", "wink"]:
			_blink_left -= delta
			if _blink_left <= 0.0:
				start_story_face_action("blink", 0.14)
				_blink_left = randf_range(maxf(0.5, blink_interval.x), maxf(maxf(0.5, blink_interval.x), blink_interval.y))
		if _effect_left <= 0.0 and automatic_playful_eyebrows and not _speaking and _expression() in ["neutral", "happy", "excited", "playful"]:
			_idle_left -= delta
			if _idle_left <= 0.0:
				start_story_face_action("eyebrow_left" if randf() < 0.5 else "eyebrow_right", 0.65)
				_idle_left = _random_idle_interval()
	var expression: String = _expression()
	_update_expression_effects(delta, expression)
	_draw_elapsed += delta
	var animated: bool = _speaking or expression == "confused" or expression == "snoring" or (expression == "angry" and animate_angry) or (expression == "sad" and (sad_tears or sad_lip_quiver_amount > 0)) or not _zs.is_empty() or not _tears.is_empty() or _wake_left > 0.0
	if _dirty or (animated and _draw_elapsed >= 1.0 / maxf(animation_fps, 1.0)):
		_dirty = false
		_draw_elapsed = 0.0
		queue_redraw()

# Particle lifetime is independent of the expression that emitted it.
# Changing face (including at story end) stops new emissions, not existing Zs.
func _update_expression_effects(delta: float, expression: String) -> void:
	if expression != _last_expression:
		_last_expression = expression
		_expression_clock = 0.0
		_dirty = true
	else:
		_expression_clock += delta

	# Advance existing particles even when their expression is no longer active.
	# Newly emitted particles start at age zero and draw at the emission point.
	_age_particles(_zs, delta)
	_age_particles(_tears, delta)

	var snoring: bool = expression == "snoring" and not _speaking
	if snoring and not _snore_active:
		_snore_clock = 0.0
		_wake_left = 0.0
		_dirty = true
	if _was_snoring_face and expression not in ["snoring", "sleepy"]:
		_wake_left = maxf(0.0, wake_seconds)
		_dirty = true
	_was_snoring_face = expression == "snoring"
	_snore_active = snoring
	if _wake_left > 0.0:
		_wake_left = maxf(0.0, _wake_left - delta)
		if _wake_left <= 0.0:
			_dirty = true
	if snoring:
		var cycle: float = maxf(0.6, snore_cycle_seconds)
		_snore_clock += delta
		# The mouth is smallest at phase zero, not half way through.
		# A full breath emits one Z on the return to that small mouth.
		if _snore_clock >= cycle:
			_snore_clock = fposmod(_snore_clock, cycle)
			_spawn_snore_z()
			_dirty = true

	var crying: bool = expression == "sad" and sad_tears
	if crying and not _sad_active:
		_tear_next = _random_range(tear_initial_delay.x, tear_initial_delay.y, 0.1)
		_tear_side = randi_range(0, 1)
	_sad_active = crying
	if crying:
		_tear_next -= delta
		if _tear_next <= 0.0:
			_spawn_tear(_tear_side)
			_tear_next = _random_range(tear_interval_min, tear_interval_max, 0.2)
			_tear_side = 1 - _tear_side
			_dirty = true


func _random_range(a: float, b: float, minimum: float = 0.0) -> float:
	var low: float = maxf(minimum, minf(a, b))
	var high: float = maxf(low, maxf(a, b))
	return randf_range(low, high)


func _spawn_snore_z() -> void:
	if _zs.size() >= 12:
		return
	var origin: Vector2 = Vector2(_snore_mouth_center()) + Vector2(0.0, -2.0)
	var jitter: float = absf(snore_z_horizontal_jitter)
	origin.x += randf_range(-jitter, jitter)
	var life_variation: float = absf(snore_z_lifetime_random)
	var drift: float = absf(snore_z_side_drift)
	# Keep the original upward-right motion, but vary its endpoint, speed and curve.
	_zs.append({
		"origin": origin,
		"age": 0.0,
		"life": maxf(0.5, snore_z_lifetime + randf_range(-life_variation, life_variation)),
		"rise": _random_range(snore_z_vertical_min, snore_z_vertical_max, 1.0),
		"drift": 6.0 + randf_range(-drift, drift),
		"sway": _random_range(snore_z_sway_min, snore_z_sway_max),
		"sway_speed": _random_range(snore_z_sway_speed_min, snore_z_sway_speed_max),
		"phase": randf_range(0.0, TAU)
	})


func _spawn_tear(side: int) -> void:
	if _tears.size() >= 12:
		return
	var eye: Vector2 = _positions["left" if side == 0 else "right"]
	var origin: Vector2 = Vector2(9.0 if side == 0 else 22.0, 12.0) + eye.round()
	var drift: float = absf(tear_side_drift)
	_tears.append({
		"origin": origin,
		"age": 0.0,
		"life": _random_range(tear_lifetime_min, tear_lifetime_max, 0.3),
		"fall": _random_range(tear_fall_distance_min, tear_fall_distance_max, 1.0),
		"drift": randf_range(-drift, drift),
		"sway": randf_range(0.1, 0.55),
		"sway_speed": randf_range(2.0, 4.0),
		"phase": randf_range(0.0, TAU),
		"fall_curve": randf_range(1.6, 2.4)
	})


func _age_particles(particles: Array[Dictionary], delta: float) -> void:
	for i in range(particles.size() - 1, -1, -1):
		var particle: Dictionary = particles[i]
		particle["age"] = float(particle["age"]) + delta
		if float(particle["age"]) >= float(particle["life"]):
			particles.remove_at(i)
			_dirty = true

func _snore_mouth_center() -> Vector2i:
	var mouth: Vector2 = _positions["mouth"]
	return Vector2i(16 + snore_mouth_offset, 18) + Vector2i(mouth.round())

func _draw_snore_mouth(ink: Color) -> void:
	var phase: float = fposmod(_snore_clock, maxf(0.6, snore_cycle_seconds)) / maxf(0.6, snore_cycle_seconds)
	# Smooth inhale, exhale and return, expressed as 3, 5 or 7-pixel rings.
	var breath: float = 0.5 - 0.5 * cos(TAU * phase)
	var radius: int = 1 + roundi(2.0 * breath)
	var center: Vector2i = _snore_mouth_center()
	if radius == 1:
		_stamp(center - Vector2i(1, 1), [".#.", "#.#", ".#."], ink)
	elif radius == 2:
		_stamp(center - Vector2i(2, 2), [".###.", "#...#", "#...#", "#...#", ".###."], ink)
	else:
		_stamp(center - Vector2i(3, 3), ["..###..", ".#...#.", "#.....#", "#.....#", "#.....#", ".#...#.", "..###.."], ink)

func _draw_expression_particles() -> void:
	for particle in _zs:
		var age: float = float(particle["age"])
		var t: float = clampf(age / float(particle["life"]), 0.0, 1.0)
		var origin: Vector2 = particle["origin"]
		var end_x: float = clampf(origin.x + float(particle["drift"]), 2.0, 29.0)
		var pos: Vector2 = origin.lerp(Vector2(end_x, origin.y - float(particle["rise"])), t)
		# Envelope starts and ends at zero, avoiding a sudden jump at emission.
		pos.x += sin(age * float(particle["sway_speed"]) + float(particle["phase"])) * float(particle["sway"]) * sin(PI * t)
		var center := Vector2i(pos.round())
		var glyph_size: int = 3 + 2 * mini(2, int(t * 3.0))
		var colour: Color = snore_z_colour
		colour.a *= minf(1.0, (1.0 - t) * 5.0)
		var half: int = floori(float(glyph_size - 1) * 0.5)
		# Pixel Z grows from 3x3 to 5x5 to 7x7 as it rises.
		for i in range(glyph_size):
			_pixel(center.x - half + i, center.y - half, colour)
			_pixel(center.x - half + i, center.y + half, colour)
			_pixel(center.x + half - i, center.y - half + i, colour)
	for particle in _tears:
		var age: float = float(particle["age"])
		var t: float = clampf(age / float(particle["life"]), 0.0, 1.0)
		var origin: Vector2 = particle["origin"]
		var pos: Vector2 = origin + Vector2(float(particle["drift"]) * t, float(particle["fall"]) * pow(t, float(particle["fall_curve"])))
		pos.x += sin(age * float(particle["sway_speed"]) + float(particle["phase"])) * float(particle["sway"]) * sin(PI * t)
		var center := Vector2i(pos.round())
		var colour: Color = tear_colour
		colour.a *= minf(1.0, (1.0 - t) * 5.0)
		_stamp(center - Vector2i(1, 1), [".#.", "###", ".#."], colour)


func _draw_sad_mouth(origin: Vector2i, ink: Color) -> void:
	# Keep the upper mouth anchored; the lower corners tremble downwards.
	# A slow envelope makes it a recurring quiver rather than a constant buzz.
	var elapsed: float = maxf(0.0, _expression_clock - maxf(0.0, sad_lip_quiver_delay))
	var envelope: float = smoothstep(0.0, 0.25, elapsed) * (0.5 - 0.5 * cos(elapsed * TAU / 2.5))
	var wave: float = 0.5 - 0.5 * cos(elapsed * maxf(0.0, sad_lip_quiver_speed))
	var drop: int = roundi(float(clampi(sad_lip_quiver_amount, 0, 2)) * wave * envelope)
	_stamp(origin, ["...###...", ".##...##."], ink)
	# Only the bottom corners move; the mouth stays at its selected offset.
	_stamp(origin + Vector2i(0, 2 + drop), ["#.......#"], ink)
	# Connect the corners to the upper mouth during the quiver.
	for y in range(drop):
		_pixel(origin.x, origin.y + 2 + y, ink)
		_pixel(origin.x + 8, origin.y + 2 + y, ink)


func _ink() -> Color:
	match _colour:
		"green": return default_face_colour
		"red": return angry_face_colour
		"amber": return confused_face_colour
		"cyan": return Color("5cecff")
		"purple": return Color("cc89ff")
		"white": return Color("f4fbff")
	if _expression() == "angry":
		return angry_face_colour
	if _expression() == "confused":
		return confused_face_colour
	if _expression() == "sad":
		return Color("62b9ff")
	return default_face_colour

func _pixel(x: int, y: int, ink: Color) -> void:
	if x < 0 or y < 0 or x >= 32 or y >= 24:
		return
	var cell: Vector2 = size / GRID
	draw_rect(Rect2(Vector2(x, y) * cell, cell), ink, true)

func _stamp(origin: Vector2i, rows: Array, ink: Color) -> void:
	for y in range(rows.size()):
		var row: String = str(rows[y])
		for x in range(row.length()):
			if row.substr(x, 1) == "#":
				_pixel(origin.x + x, origin.y + y, ink)

func _spiral(center: Vector2i, ink: Color) -> void:
	# One-pixel-wide inward path, rotated in four discrete frames.
	var corners: Array[Vector2i] = [Vector2i(-3, 3), Vector2i(-3, -3), Vector2i(3, -3), Vector2i(3, 3), Vector2i(-1, 3), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(0, 1)]
	var turns: int = int(_clock * 5.0) % 4
	for i in range(corners.size() - 1):
		var a: Vector2i = corners[i]
		var b: Vector2i = corners[i + 1]
		var distance: int = absi(b.x - a.x) + absi(b.y - a.y)
		for j in range(distance + 1):
			var p: Vector2i = a + Vector2i(signi(b.x - a.x), signi(b.y - a.y)) * j
			for turn in range(turns):
				p = Vector2i(-p.y, p.x)
			_pixel(center.x + p.x, center.y + p.y, ink)

func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	draw_rect(Rect2(Vector2.ZERO, size), black_level, true)
	var face: String = _expression()
	var ink: Color = _ink()
	var anger_time: float = maxf(0.0, _expression_clock - maxf(0.0, angry_initial_delay))
	var anger_phase: float = fposmod(anger_time, maxf(0.4, angry_cycle_seconds)) / maxf(0.4, angry_cycle_seconds)
	var tense: bool = face == "angry" and animate_angry and anger_phase > 0.35 and anger_phase < 0.75
	var wake_ratio: float = _wake_left / maxf(0.001, wake_seconds)
	for side in range(2):
		var eye_position: Vector2 = _positions["left" if side == 0 else "right"]
		var shift := Vector2i(eye_position.round())
		var center := Vector2i(9 if side == 0 else 22, 8) + shift
		var origin := center - Vector2i(2, 3)
		var wink: bool = (face == "wink" and side == 0) or (_effect == "wink_left" and side == 0) or (_effect == "wink_right" and side == 1) or _effect == "blink"
		if wink or face in ["sleepy", "snoring"] or (face == "neutral" and wake_ratio > 0.65):
			_stamp(origin, [".....", ".....", ".....", "#####", ".....", ".....", "....."], ink)
		elif face == "neutral" and wake_ratio > 0.15:
			_stamp(origin, [".....", ".....", ".###.", "#####", ".###.", ".....", "....."], ink)
		elif face == "confused":
			_spiral(center, ink)
		elif face in ["happy", "playful"]:
			_stamp(origin, [".###.", "#####", "#...#", "#...#", ".....", ".....", "....."], ink)
		elif face == "angry":
			var shape: Array = ["#....", "##...", "####.", "#####", "#####", ".###.", ".###."] if side == 0 else ["....#", "...##", ".####", "#####", "#####", ".###.", ".###."]
			if tense:
				shape[5] = "....."
				shape[6] = "....."
			_stamp(origin, shape, ink)
		elif face in ["excited", "surprised"]:
			_stamp(origin, [".###.", "#####", "#####", "#####", "#####", "#####", ".###."], ink)
		elif face == "sad":
			_stamp(origin, [".....", "...##", "..###", ".####", ".####", ".###.", ".###."], ink)
		else:
			_stamp(origin, [".###.", "#####", "#####", "#####", "#####", "#####", ".###."], ink)
		if show_eyebrows:
			var active: bool = _effect == "eyebrow_both" or (_effect == "eyebrow_left" and side == 0) or (_effect == "eyebrow_right" and side == 1)
			var lift: int = _brow_lift if active else 0
			# Keep each eyebrow above its eye and within the display.
			var brow_y: int = maxi(0, center.y - 5 - lift + (1 if tense else 0))
			var brow: Array = ["#####"]
			if face == "angry":
				brow = ["###..", "..###"] if side == 0 else ["..###", "###.."]
			_stamp(Vector2i(center.x - 2, brow_y), brow, ink)
	var mouth_position: Vector2 = _positions["mouth"]
	var mouth_shift := Vector2i(mouth_position.round())
	if _speaking:
		var mouth: Array = [".#######.", "#########", ".#######."] if int(_clock * 10.0) % 2 == 0 else [".........", "#########", "........."]
		_stamp(Vector2i(11, 17) + mouth_shift, mouth, ink)
	elif face in ["happy", "excited", "playful", "wink"]:
		_stamp(Vector2i(11, 16) + mouth_shift, ["#.......#", ".##...##.", "...###..."], ink)
	elif face == "snoring":
		_draw_snore_mouth(ink)
	elif face == "angry" and tense:
		_stamp(Vector2i(11, 16) + mouth_shift, ["..#####..", "##.....##", "#########"], ink)
	elif face == "sad":
		_draw_sad_mouth(Vector2i(11, 16) + mouth_shift, ink)
	elif face == "angry":
		_stamp(Vector2i(11, 16) + mouth_shift, ["...###...", ".##...##.", "#.......#"], ink)
	elif face == "surprised":
		_stamp(Vector2i(13, 16) + mouth_shift, [".###.", "#...#", "#...#", ".###."], ink)
	elif face == "confused":
		_stamp(Vector2i(12, 17) + mouth_shift, ["##..##.", "..##..#"], ink)
	else:
		_stamp(Vector2i(11, 18) + mouth_shift, ["#########"], ink)
	_draw_expression_particles()
