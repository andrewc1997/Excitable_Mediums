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
	TALK_2,
	EXCITED
}

@export var expression: FaceExpression = FaceExpression.NEUTRAL:
	set(value):
		expression = value
		queue_redraw()

@export_group("Display")
@export var columns: int = 32:
	set(value):
		columns = max(1, value)
		queue_redraw()

@export var rows: int = 24:
	set(value):
		rows = max(1, value)
		queue_redraw()

@export var outer_margin: float = 0.02:
	set(value):
		outer_margin = clampf(value, 0.0, 0.45)
		queue_redraw()

@export var pixel_gap_ratio: float = 0.14:
	set(value):
		pixel_gap_ratio = clampf(value, 0.0, 0.45)
		queue_redraw()

@export_group("Colors")
@export var background_color: Color = Color(0.0, 0.0, 0.0, 1.0):
	set(value):
		background_color = value
		queue_redraw()

@export var pixel_on_color: Color = Color(0.35, 1.0, 0.28, 1.0):
	set(value):
		pixel_on_color = value
		queue_redraw()

@export_group("Blinking")
@export var automatic_blinking: bool = true
@export var minimum_blink_interval: float = 2.0
@export var maximum_blink_interval: float = 5.0
@export var blink_duration: float = 0.16

var blink_timer: float = 0.0
var blink_elapsed: float = 0.0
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
		blink_elapsed += delta
		var t: float = blink_elapsed / maxf(blink_duration, 0.001)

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
	blink_elapsed = 0.0

func schedule_next_blink() -> void:
	blink_timer = randf_range(
		minimum_blink_interval,
		maxf(maximum_blink_interval, minimum_blink_interval)
	)

func set_expression(new_expression: FaceExpression) -> void:
	expression = new_expression

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), background_color, true)

	var margin_px := size * outer_margin
	var draw_rect_area := Rect2(
		margin_px,
		size - margin_px * 2.0
	)

	draw_expression(draw_rect_area)

func draw_expression(area: Rect2) -> void:
	match expression:
		FaceExpression.NEUTRAL:
			draw_neutral(area)
		FaceExpression.HAPPY:
			draw_happy(area)
		FaceExpression.ANGRY:
			draw_angry(area)
		FaceExpression.SAD:
			draw_sad(area)
		FaceExpression.SURPRISED:
			draw_surprised(area)
		FaceExpression.SLEEPY:
			draw_sleepy(area)
		FaceExpression.TALK_1:
			draw_talk_1(area)
		FaceExpression.TALK_2:
			draw_talk_2(area)
		FaceExpression.EXCITED:
			draw_excited(area)

func draw_px(area: Rect2, x: int, y: int, w: int = 1, h: int = 1, color: Color = pixel_on_color) -> void:
	var cell_w := area.size.x / float(columns)
	var cell_h := area.size.y / float(rows)

	var gap_x := cell_w * pixel_gap_ratio
	var gap_y := cell_h * pixel_gap_ratio

	var rect := Rect2(
		area.position + Vector2(x * cell_w, y * cell_h),
		Vector2(w * cell_w, h * cell_h)
	)

	rect.position += Vector2(gap_x * 0.5, gap_y * 0.5)
	rect.size -= Vector2(gap_x, gap_y)

	draw_rect(rect, color, true)

func draw_hline(area: Rect2, x: int, y: int, len: int, thickness: int = 1) -> void:
	draw_px(area, x, y, len, thickness)

func draw_eye_block(area: Rect2, x: int, y: int, w: int, h: int) -> void:
	var actual_h := h

	if eye_open < 0.25:
		actual_h = 1
	elif eye_open < 0.6:
		actual_h = maxi(2, int(round(h * 0.45)))

	draw_px(area, x, y + int((h - actual_h) * 0.5), w, actual_h)

func draw_neutral(area: Rect2) -> void:
	draw_eye_block(area, 7, 5, 4, 7)
	draw_eye_block(area, 21, 5, 4, 7)
	draw_hline(area, 13, 17, 6, 1)

func draw_happy(area: Rect2) -> void:
	draw_eye_block(area, 7, 7, 4, 3)
	draw_eye_block(area, 21, 7, 4, 3)

	draw_px(area, 12, 16, 1, 1)
	draw_px(area, 13, 17, 1, 1)
	draw_px(area, 14, 18, 4, 1)
	draw_px(area, 18, 17, 1, 1)
	draw_px(area, 19, 16, 1, 1)

func draw_angry(area: Rect2) -> void:
	draw_px(area, 6, 4, 2, 1)
	draw_px(area, 8, 5, 2, 1)
	draw_px(area, 10, 6, 2, 1)

	draw_px(area, 20, 6, 2, 1)
	draw_px(area, 22, 5, 2, 1)
	draw_px(area, 24, 4, 2, 1)

	draw_eye_block(area, 7, 7, 4, 4)
	draw_eye_block(area, 21, 7, 4, 4)

	draw_px(area, 12, 18, 1, 1)
	draw_px(area, 13, 17, 6, 1)
	draw_px(area, 19, 18, 1, 1)

func draw_sad(area: Rect2) -> void:
	draw_px(area, 6, 6, 2, 1)
	draw_px(area, 8, 5, 2, 1)
	draw_px(area, 10, 4, 2, 1)

	draw_px(area, 20, 4, 2, 1)
	draw_px(area, 22, 5, 2, 1)
	draw_px(area, 24, 6, 2, 1)

	draw_eye_block(area, 7, 7, 4, 4)
	draw_eye_block(area, 21, 7, 4, 4)

	draw_px(area, 12, 17, 1, 1)
	draw_px(area, 13, 18, 6, 1)
	draw_px(area, 19, 17, 1, 1)

func draw_surprised(area: Rect2) -> void:
	draw_eye_block(area, 7, 5, 4, 8)
	draw_eye_block(area, 21, 5, 4, 8)

	draw_px(area, 14, 16, 4, 4)
	draw_px(area, 15, 17, 2, 2, background_color)

func draw_sleepy(area: Rect2) -> void:
	draw_hline(area, 7, 8, 4, 1)
	draw_hline(area, 21, 8, 4, 1)
	draw_hline(area, 13, 18, 6, 1)

func draw_talk_1(area: Rect2) -> void:
	draw_eye_block(area, 7, 5, 4, 7)
	draw_eye_block(area, 21, 5, 4, 7)
	draw_px(area, 14, 16, 4, 3)

func draw_talk_2(area: Rect2) -> void:
	draw_eye_block(area, 7, 5, 4, 7)
	draw_eye_block(area, 21, 5, 4, 7)
	draw_px(area, 13, 15, 6, 5)

func draw_excited(area: Rect2) -> void:
	# Raised, happy eyes.
	if eye_open < 0.25:
		draw_hline(area, 6, 9, 6, 1)
		draw_hline(area, 20, 9, 6, 1)

	else:
		draw_px(area, 6, 9, 1, 2)
		draw_px(area, 7, 7, 1, 3)
		draw_px(area, 8, 6, 2, 2)
		draw_px(area, 10, 7, 1, 3)
		draw_px(area, 11, 9, 1, 2)

		draw_px(area, 20, 9, 1, 2)
		draw_px(area, 21, 7, 1, 3)
		draw_px(area, 22, 6, 2, 2)
		draw_px(area, 24, 7, 1, 3)
		draw_px(area, 25, 9, 1, 2)

	# Wide, enthusiastic grin.
	draw_px(area, 11, 15, 10, 2)
	draw_px(area, 12, 17, 8, 2)
	draw_px(area, 13, 19, 6, 1)

	# Dark section inside the mouth.
	draw_px(area,13,17,6,1,
		background_color
	)
