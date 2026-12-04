class_name RobotStoryCanvas
extends Control

@export var sky_color: Color = Color(0.98, 0.67, 0.28, 1.0)
@export var horizon_color: Color = Color(0.90, 0.70, 0.30, 1.0)
@export var ground_color: Color = Color(0.78, 0.52, 0.18, 1.0)
@export var wagon_color: Color = Color(0.48, 0.28, 0.10, 1.0)
@export var wheel_color: Color = Color(0.16, 0.09, 0.04, 1.0)
@export var accent_color: Color = Color(0.45, 1.0, 0.35, 1.0)

@export var speed: float = 38.0
@export var enabled_animation: bool = true

var story_time: float = 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	queue_redraw()

func _process(delta: float) -> void:
	if visible and enabled_animation:
		story_time += delta
		queue_redraw()

func _draw() -> void:
	var s := size

	draw_rect(Rect2(Vector2.ZERO, s), sky_color, true)
	draw_rect(Rect2(Vector2(0, s.y * 0.58), Vector2(s.x, s.y * 0.42)), ground_color, true)

	draw_circle(Vector2(s.x * 0.82, s.y * 0.18), s.y * 0.08, horizon_color)

	draw_dune(
		Vector2(0, s.y * 0.62),
		Vector2(s.x * 0.38, s.y * 0.50),
		Vector2(s.x * 0.72, s.y * 0.63)
	)

	draw_dune(
		Vector2(s.x * 0.45, s.y * 0.66),
		Vector2(s.x * 0.76, s.y * 0.54),
		Vector2(s.x, s.y * 0.68)
	)

	var wagon_x := wrapf(story_time * speed, -70.0, s.x + 70.0)
	var wagon_y := s.y * 0.70 + sin(story_time * 6.0) * 2.0

	draw_wagon(Vector2(wagon_x, wagon_y))

	# Little text dots / “storytelling” decoration
	for i in range(4):
		var px := 18.0 + float(i) * 10.0
		draw_rect(Rect2(Vector2(px, 18.0), Vector2(5, 5)), accent_color, true)

func draw_dune(a: Vector2, b: Vector2, c: Vector2) -> void:
	var points := PackedVector2Array([a, b, c, Vector2(c.x, size.y), Vector2(a.x, size.y)])
	draw_colored_polygon(points, horizon_color)

func draw_wagon(pos: Vector2) -> void:
	var body := Rect2(pos + Vector2(-24, -22), Vector2(48, 18))
	draw_rect(body, wagon_color, true)

	draw_line(
		pos + Vector2(-28, -4),
		pos + Vector2(-40, -16),
		wagon_color,
		3.0
	)

	draw_line(
		pos + Vector2(28, -4),
		pos + Vector2(40, -16),
		wagon_color,
		3.0
	)

	draw_circle(pos + Vector2(-15, 2), 8.0, wheel_color)
	draw_circle(pos + Vector2(15, 2), 8.0, wheel_color)

	draw_circle(pos + Vector2(-15, 2), 3.0, ground_color)
	draw_circle(pos + Vector2(15, 2), 3.0, ground_color)

	draw_line(
		pos + Vector2(24, -14),
		pos + Vector2(42, -20),
		wagon_color,
		3.0
	)

	# Simple little rider block
	draw_rect(
		Rect2(pos + Vector2(-4, -34), Vector2(8, 10)),
		accent_color,
		true
	)
