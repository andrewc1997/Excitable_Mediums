class_name RobotDisplayController
extends Node

@export var face_display: RobotFaceCanvas
@export var story_display: RobotStoryCanvas

func _ready() -> void:
	show_face()

func show_face() -> void:
	if face_display != null:
		face_display.visible = true
	if story_display != null:
		story_display.visible = false

func show_story() -> void:
	if face_display != null:
		face_display.visible = false
	if story_display != null:
		story_display.visible = true

func set_expression(expr: RobotFaceCanvas.FaceExpression) -> void:
	if face_display != null:
		face_display.set_expression(expr)

func blink() -> void:
	if face_display != null:
		face_display.blink()

func start_wagon_story(duration: float = 6.0) -> void:
	show_story()
	_return_to_face_after(duration)

func _return_to_face_after(duration: float) -> void:
	await get_tree().create_timer(duration).timeout
	show_face()
