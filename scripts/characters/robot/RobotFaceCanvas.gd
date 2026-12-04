class_name RobotFaceCanvas
extends Control

enum FaceExpression {
	NEUTRAL,
	HAPPY,
	ANGRY,
	SAD,
	SURPRISED,
	SLEEPY,
	TALK_1,
	TALK_2
}

@export var expression: FaceExpression = FaceExpression.NEUTRAL

@export_group("Colors")
@export var background_color: Color = Color(0.0, 0.0, 0.0, 1.0)
@export var face_color: Color = Color(0.45, 1.0, 0.35, 1.0)
@export var dark_face_color: Color = Color(0.14, 0.35, 0.12, 1.0)

@export_group("Blinking")
@export var automatic_blinking: bool = true
@export var minimum_blink_interval: float = 2.0
@export var maximum_blink_interval: float = 5.0
@export var blink_duration: float = 0.16

@export_group("Face Motion")
@export var look_offset: Vector2 = Vector2.ZERO
@export var brow_amount: float = 1.0

var blink_timer: float = 0.0
var blink_progress: float = 0.0
var blinking: bool = false
var eye_open: float = 1.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	schedule_next_blink()
	queue_redraw()

func _process(delta: float) -> void:
	update_blink(delta)
	queue_redraw()

func update_blink(delta: float) -> void:
	if blinking:
		blink_progress += delta
		var t: float = blink_progress / maxf(blink_duration, 0.001)

		if t < 0.5:
			eye_open = lerpf(1.0, 0.0, t / 0.5)
		else:
			eye_open = lerpf(0.0, 1.0, (t - 0.5) / 0.5)

		if t >= 1.0:
			blinking = false
			eye_open = 1.0
			schedule_next_blink()

		return

	if not automatic_blinking:
		return

	blink_timer -= delta
	if blink_timer <= 0.0:
		blink()

func blink() -> void:
	blinking = true
	blink_progress = 0.0

func schedule_next_blink() -> void:
	blink_timer = randf_range(
		minimum_blink_interval,
		maxf(maximum_blink_interval, minimum_blink_interval)
	)

func set_expression(new_expression: FaceExpression) -> void:
	expression = new_expression
	queue_redraw()

func _draw() -> void:
	var s: Vector2 = size

	draw_rect(Rect2(Vector2.ZERO, s), background_color, true)

	var left_eye: Vector2 = Vector2(s.x * 0.33, s.y * 0.36)
	var right_eye: Vector2 = Vector2(s.x * 0.67, s.y * 0.36)

	var gaze_offset: Vector2 = look_offset * s.y * 0.04
	left_eye += gaze_offset
	right_eye += gaze_offset

	draw_eyebrows(left_eye, right_eye)
	draw_eyes(left_eye, right_eye)
	draw_mouth()

func draw_eyes(left_eye: Vector2, right_eye: Vector2) -> void:
	var eye_w: float = size.x * 0.08
	var eye_h: float = size.y * 0.22 * maxf(eye_open, 0.08)

	match expression:
		FaceExpression.HAPPY:
			eye_h *= 0.55
		FaceExpression.ANGRY:
			eye_h *= 0.75
		FaceExpression.SAD:
			eye_h *= 0.75
		FaceExpression.SURPRISED:
			eye_h *= 1.15
			eye_w *= 1.10
		FaceExpression.SLEEPY:
			eye_h *= 0.18
		FaceExpression.TALK_1, FaceExpression.TALK_2:
			eye_h *= 0.95
		_:
			pass

	draw_rect_centered(left_eye, Vector2(eye_w, eye_h), face_color)
	draw_rect_centered(right_eye, Vector2(eye_w, eye_h), face_color)

	if expression != FaceExpression.SLEEPY and eye_open > 0.2:
		var pupil_size := Vector2(eye_w * 0.22, eye_h * 0.22)
		draw_rect_centered(left_eye, pupil_size, dark_face_color)
		draw_rect_centered(right_eye, pupil_size, dark_face_color)

func draw_eyebrows(left_eye: Vector2, right_eye: Vector2) -> void:
	var brow_y: float = size.y * 0.24
	var brow_len: float = size.x * 0.11
	var left_a := Vector2(left_eye.x - brow_len * 0.5, brow_y)
	var left_b := Vector2(left_eye.x + brow_len * 0.5, brow_y)
	var right_a := Vector2(right_eye.x - brow_len * 0.5, brow_y)
	var right_b := Vector2(right_eye.x + brow_len * 0.5, brow_y)

	var tilt: float = size.y * 0.03 * brow_amount

	match expression:
		FaceExpression.ANGRY:
			left_a.y += tilt
			left_b.y -= tilt
			right_a.y -= tilt
			right_b.y += tilt
		FaceExpression.SAD:
			left_a.y -= tilt
			left_b.y += tilt
			right_a.y += tilt
			right_b.y -= tilt
		FaceExpression.HAPPY:
			left_a.y -= tilt * 0.4
			left_b.y -= tilt * 0.4
			right_a.y -= tilt * 0.4
			right_b.y -= tilt * 0.4
		FaceExpression.SLEEPY:
			left_a.y += tilt * 0.2
			left_b.y += tilt * 0.2
			right_a.y += tilt * 0.2
			right_b.y += tilt * 0.2
		_:
			pass

	draw_line(left_a, left_b, face_color, 4.0)
	draw_line(right_a, right_b, face_color, 4.0)

func draw_mouth() -> void:
	var center := Vector2(size.x * 0.5, size.y * 0.68)

	match expression:
		FaceExpression.HAPPY:
			draw_arc_smile(center, size.x * 0.12, false)
		FaceExpression.ANGRY, FaceExpression.SAD:
			draw_arc_smile(center + Vector2(0, size.y * 0.03), size.x * 0.10, true)
		FaceExpression.SURPRISED:
			draw_circle(center, size.x * 0.028, face_color)
			draw_circle(center, size.x * 0.014, background_color)
		FaceExpression.SLEEPY:
			draw_line(
				center + Vector2(-size.x * 0.06, 0),
				center + Vector2(size.x * 0.06, 0),
				face_color,
				4.0
			)
		FaceExpression.TALK_1:
			draw_rect_centered(center, Vector2(size.x * 0.09, size.y * 0.045), face_color)
		FaceExpression.TALK_2:
			draw_rect_centered(center, Vector2(size.x * 0.12, size.y * 0.07), face_color)
		_:
			draw_line(
				center + Vector2(-size.x * 0.05, 0),
				center + Vector2(size.x * 0.05, 0),
				face_color,
				4.0
			)

func draw_rect_centered(center: Vector2, rect_size: Vector2, color: Color) -> void:
	draw_rect(
		Rect2(center - rect_size * 0.5, rect_size),
		color,
		true
	)

func draw_arc_smile(center: Vector2, radius: float, invert: bool) -> void:
	var points: PackedVector2Array = []
	var start_angle := PI * 0.15
	var end_angle := PI * 0.85

	if invert:
		start_angle = PI * 1.15
		end_angle = PI * 1.85

	var steps := 16
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var a := lerpf(start_angle, end_angle, t)
		points.append(center + Vector2(cos(a), sin(a)) * radius)

	draw_polyline(points, face_color, 4.0)
