
@tool
class_name RobotPincerControl
extends SkeletonModifier3D

# ==========================================
# INDEPENDENT PINCER CONTROLS
# 0 = Fully open
# 1 = Fully closed
# ==========================================

@export_group("Pincer Controls")

@export_range(0.0, 1.0, 0.01)
var left_top_closure: float = 0.0

@export_range(0.0, 1.0, 0.01)
var left_bottom_closure: float = 0.0

@export_range(0.0, 1.0, 0.01)
var right_top_closure: float = 0.0

@export_range(0.0, 1.0, 0.01)
var right_bottom_closure: float = 0.0

# ==========================================
# BONE REFERENCES
# ==========================================

@export_group("Pincer Bones")

@export var left_top_bone: String = ""
@export var left_bottom_bone: String = ""
@export var right_top_bone: String = ""
@export var right_bottom_bone: String = ""

# ==========================================
# LOCAL ROTATION AXES
# ==========================================

@export_group("Rotation Axes")

@export var left_top_axis := Vector3.RIGHT
@export var left_bottom_axis := Vector3.RIGHT

@export var right_top_axis := Vector3.RIGHT
@export var right_bottom_axis := Vector3.RIGHT

# ==========================================
# ROTATION LIMITS
# X = Open angle in degrees
# Y = Closed angle in degrees
# ==========================================

@export_group("Rotation Limits")

@export var left_top_angles := Vector2(0.0, 25.0)
@export var left_bottom_angles := Vector2(0.0, -25.0)

@export var right_top_angles := Vector2(0.0, 25.0)
@export var right_bottom_angles := Vector2(0.0, -25.0)

# ==========================================
# MOVEMENT
# ==========================================

@export_group("Movement")

@export_range(0.1, 20.0, 0.1)
var movement_speed: float = 4.0

# ==========================================
# INTERNAL VARIABLES
# ==========================================

var current_closure := Vector4.ZERO


func _ready() -> void:

	current_closure = get_target_closure()

	if not Engine.is_editor_hint():
		print_pincer_bones()


func _process(delta: float) -> void:

	if Engine.is_editor_hint():
		return

	var target: Vector4 = get_target_closure()

	var step: float = movement_speed * delta

	current_closure.x = move_toward(
		current_closure.x, target.x, step
	)

	current_closure.y = move_toward(
		current_closure.y, target.y, step
	)

	current_closure.z = move_toward(
		current_closure.z, target.z, step
	)

	current_closure.w = move_toward(
		current_closure.w, target.w, step
	)


# ==========================================
# SKELETON MODIFICATION
# ==========================================

func _process_modification() -> void:

	var skeleton: Skeleton3D = get_skeleton()

	if skeleton == null:
		return

	var closure: Vector4 = current_closure

	# Allow immediate preview in the editor.
	if Engine.is_editor_hint():
		closure = get_target_closure()

	apply_pincer(
		skeleton,
		left_top_bone,
		left_top_axis,
		left_top_angles,
		closure.x
	)

	apply_pincer(
		skeleton,
		left_bottom_bone,
		left_bottom_axis,
		left_bottom_angles,
		closure.y
	)

	apply_pincer(
		skeleton,
		right_top_bone,
		right_top_axis,
		right_top_angles,
		closure.z
	)

	apply_pincer(
		skeleton,
		right_bottom_bone,
		right_bottom_axis,
		right_bottom_angles,
		closure.w
	)


func apply_pincer(
	skeleton: Skeleton3D,
	bone_name: String,
	axis: Vector3,
	angles: Vector2,
	closure: float
) -> void:

	if bone_name.is_empty():
		return

	var bone_id: int = skeleton.find_bone(bone_name)

	if bone_id == -1:
		return

	if axis.length_squared() < 0.0001:
		return

	# Preserve the original local bone orientation.
	var rest_rotation: Quaternion = (
		skeleton.get_bone_rest(bone_id)
		.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	# Calculate an angle within the configured limits.
	var angle: float = lerpf(
		angles.x,
		angles.y,
		clampf(closure, 0.0, 1.0)
	)

	var offset_rotation := Quaternion(
		axis.normalized(),
		deg_to_rad(angle)
	)

	var final_rotation: Quaternion = (
		rest_rotation * offset_rotation
	).normalized()

	skeleton.set_bone_pose_rotation(
		bone_id,
		final_rotation
	)


func get_target_closure() -> Vector4:

	return Vector4(
		clampf(left_top_closure, 0.0, 1.0),
		clampf(left_bottom_closure, 0.0, 1.0),
		clampf(right_top_closure, 0.0, 1.0),
		clampf(right_bottom_closure, 0.0, 1.0)
	)


# ==========================================
# PUBLIC CLAW COMMANDS
# ==========================================

func set_left_claw(amount: float) -> void:

	left_top_closure = clampf(amount, 0.0, 1.0)
	left_bottom_closure = left_top_closure


func set_right_claw(amount: float) -> void:

	right_top_closure = clampf(amount, 0.0, 1.0)
	right_bottom_closure = right_top_closure


func open_left_claw() -> void:
	set_left_claw(0.0)


func close_left_claw() -> void:
	set_left_claw(1.0)


func open_right_claw() -> void:
	set_right_claw(0.0)


func close_right_claw() -> void:
	set_right_claw(1.0)


func open_both_claws() -> void:
	set_left_claw(0.0)
	set_right_claw(0.0)


func close_both_claws() -> void:
	set_left_claw(1.0)
	set_right_claw(1.0)


func relaxed_claws() -> void:
	set_left_claw(0.2)
	set_right_claw(0.2)


# ==========================================
# DIAGNOSTICS
# ==========================================

func print_pincer_bones() -> void:

	var skeleton: Skeleton3D = get_skeleton()

	if skeleton == null:
		return

	print("")
	print("===== PINCER BONES =====")

	for i in range(skeleton.get_bone_count()):

		var bone_name: String = skeleton.get_bone_name(i)

		if "pinc" in bone_name.to_lower():

			print(
				"Bone ID: ", i,
				" | Name: ", bone_name
			)

	print("========================")
