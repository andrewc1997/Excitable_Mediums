
class_name RobotFace
extends Node

# ==========================================
# EXPRESSIONS
# ==========================================

enum FaceExpression {
	NEUTRAL,
	HAPPY,
	ANGRY,
	SAD,
	SURPRISED,
	SLEEPY
}

@export_group("Expression")

@export var expression: FaceExpression = FaceExpression.NEUTRAL

# ==========================================
# SCREEN REFERENCE
# ==========================================

@export_group("Screen")

@export var screen_mesh: MeshInstance3D
@export var surface_index: int = 0

# ==========================================
# AUTOMATIC BLINKING
# ==========================================

@export_group("Blinking")

@export var automatic_blinking: bool = true

@export var minimum_blink_interval: float = 2.0
@export var maximum_blink_interval: float = 5.0

@export var blink_duration: float = 0.22
@export var double_blink_chance: float = 0.15

# ==========================================
# INTERNAL VARIABLES
# ==========================================

var face_material: ShaderMaterial

var blink_timer: float = 0.0
var blink_elapsed: float = 0.0

var is_blinking: bool = false
var second_blink_pending: bool = false

var expression_timer: float = -1.0


func _ready() -> void:

	if screen_mesh == null or screen_mesh.mesh == null:

		push_error("RobotFace: Screen mesh missing.")
		set_process(false)
		return

	if surface_index < 0 or surface_index >= \
		screen_mesh.mesh.get_surface_count():

		push_error("RobotFace: Invalid surface index.")
		set_process(false)
		return

	face_material = screen_mesh.get_active_material(
		surface_index
	) as ShaderMaterial

	if face_material == null:

		push_error("RobotFace: ShaderMaterial missing.")
		set_process(false)
		return

	# Give this robot its own material.
	face_material = face_material.duplicate() as ShaderMaterial

	if screen_mesh.material_override != null:

		screen_mesh.material_override = face_material

	else:

		screen_mesh.set_surface_override_material(
			surface_index,
			face_material
		)

	face_material.set_shader_parameter(
		"eye_open",
		1.0
	)

	face_material.set_shader_parameter(
		"expression",
		int(expression)
	)

	schedule_next_blink()


func _process(delta: float) -> void:

	update_expression(delta)
	update_blinking(delta)


# ==========================================
# EXPRESSION CONTROLLER
# ==========================================

func update_expression(delta: float) -> void:

	if expression_timer > 0.0:

		expression_timer -= delta

		if expression_timer <= 0.0:

			expression_timer = -1.0
			expression = FaceExpression.NEUTRAL

	face_material.set_shader_parameter(
		"expression",
		int(expression)
	)


func set_expression(
	new_expression: FaceExpression
) -> void:

	expression = new_expression
	expression_timer = -1.0


func show_expression(
	new_expression: FaceExpression,
	duration: float = 2.0
) -> void:

	expression = new_expression
	expression_timer = maxf(duration, 0.001)


func return_to_neutral() -> void:

	set_expression(FaceExpression.NEUTRAL)


# ==========================================
# BLINK CONTROLLER
# ==========================================

func update_blinking(delta: float) -> void:

	if is_blinking:

		blink_elapsed += delta

		var progress: float = (
			blink_elapsed / maxf(blink_duration, 0.01)
		)

		var openness: float = 1.0

		# Closing phase.
		if progress < 0.35:

			openness = 1.0 - progress / 0.35

		# Briefly hold closed.
		elif progress < 0.50:

			openness = 0.0

		# Reopening phase.
		else:

			openness = clampf(
				(progress - 0.50) / 0.50,
				0.0,
				1.0
			)

		face_material.set_shader_parameter(
			"eye_open",
			openness
		)

		if progress >= 1.0:

			finish_blink()

		return

	if not automatic_blinking:

		return

	blink_timer -= delta

	if blink_timer <= 0.0:

		blink()


func blink() -> void:

	if is_blinking:

		return

	is_blinking = true
	blink_elapsed = 0.0


func finish_blink() -> void:

	is_blinking = false

	face_material.set_shader_parameter(
		"eye_open",
		1.0
	)

	if second_blink_pending:

		second_blink_pending = false
		schedule_next_blink()

	elif automatic_blinking and \
		randf() < double_blink_chance:

		blink_timer = 0.15
		second_blink_pending = true

	else:

		schedule_next_blink()


func schedule_next_blink() -> void:

	blink_timer = randf_range(
		minimum_blink_interval,
		maxf(
			maximum_blink_interval,
			minimum_blink_interval
		)
	)


func set_blinking(value: bool) -> void:

	automatic_blinking = value
	second_blink_pending = false

	if value:

		schedule_next_blink()
