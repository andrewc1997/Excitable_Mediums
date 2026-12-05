
@tool
class_name RobotWristRotation
extends SkeletonModifier3D

# ==========================================
# WRIST BONES
# ==========================================

@export_group("Wrist Bones")

@export var left_wrist_bone: String = "Wrist.L"
@export var right_wrist_bone: String = "Wrist.R"

# ==========================================
# LEFT WRIST
# ==========================================

@export_group("Left Wrist Rotation")

@export var left_rotation_degrees := Vector3.ZERO

@export var left_spin_axis := Vector3.UP
@export var left_wrist_rotation: float = 0.0
@export var left_spin_speed: float = 0.0

# ==========================================
# RIGHT WRIST
# Locked to local Y-axis
# ==========================================

@export_group("Right Wrist Rotation")

@export var right_wrist_rotation: float = 0.0
@export var right_spin_speed: float = 0.0


# ==========================================
# CONTINUOUS ROTATION
# ==========================================

func _process(delta: float) -> void:

	if Engine.is_editor_hint():
		return

	if not active:
		return

	if not is_zero_approx(left_spin_speed):

		left_wrist_rotation = wrapf(
			left_wrist_rotation
			+ left_spin_speed * delta,
			0.0,
			360.0
		)

	if not is_zero_approx(right_spin_speed):

		right_wrist_rotation = wrapf(
			right_wrist_rotation
			+ right_spin_speed * delta,
			0.0,
			360.0
		)


# ==========================================
# SKELETON MODIFICATION
# ==========================================

func _process_modification() -> void:

	var skeleton: Skeleton3D = get_skeleton()

	if skeleton == null:
		return

	var left_alignment := Quaternion.from_euler(
		left_rotation_degrees * PI / 180.0
	)

	var left_axis: Vector3 = left_spin_axis

	if left_axis.length_squared() < 0.0001:
		left_axis = Vector3.UP

	var left_spin := Quaternion(
		left_axis.normalized(),
		deg_to_rad(
			wrapf(left_wrist_rotation, 0.0, 360.0)
		)
	)

	var right_spin := Quaternion(
		Vector3.UP,
		deg_to_rad(
			wrapf(right_wrist_rotation, 0.0, 360.0)
		)
	)

	update_wrist(
		skeleton,
		left_wrist_bone,
		left_alignment * left_spin
	)

	update_wrist(
		skeleton,
		right_wrist_bone,
		right_spin
	)


# ==========================================
# APPLY BONE ROTATION
# ==========================================

func update_wrist(
	skeleton: Skeleton3D,
	bone_name: String,
	offset: Quaternion
) -> void:

	var bone_id: int = skeleton.find_bone(bone_name)

	if bone_id == -1:
		return

	var rest_rotation: Quaternion = (
		skeleton.get_bone_rest(bone_id)
		.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	var final_rotation: Quaternion = (
		rest_rotation * offset
	).normalized()

	skeleton.set_bone_pose_rotation(
		bone_id,
		final_rotation
	)


# ==========================================
# MANUAL WRIST CONTROLS
# ==========================================

func set_left_wrist(angles: Vector3) -> void:

	left_rotation_degrees = angles


func set_left_wrist_angle(angle: float) -> void:

	left_wrist_rotation = angle


func set_right_wrist(angle: float) -> void:

	right_wrist_rotation = angle


func rotate_left_wrist(amount: float) -> void:

	left_wrist_rotation += amount


func rotate_right_wrist(amount: float) -> void:

	right_wrist_rotation += amount


# ==========================================
# CONTINUOUS SPIN CONTROLS
# ==========================================

func spin_left_wrist(speed: float) -> void:

	left_spin_speed = speed


func spin_right_wrist(speed: float) -> void:

	right_spin_speed = speed


func spin_both_wrists(
	left_speed: float,
	right_speed: float
) -> void:

	left_spin_speed = left_speed
	right_spin_speed = right_speed


func stop_spinning() -> void:

	left_spin_speed = 0.0
	right_spin_speed = 0.0


func reset_wrists() -> void:

	stop_spinning()

	left_rotation_degrees = Vector3.ZERO
	left_wrist_rotation = 0.0
	right_wrist_rotation = 0.0
