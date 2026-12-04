
@tool
class_name RobotWristRotation
extends SkeletonModifier3D

@export_group("Wrist Bones")

@export var left_wrist_bone: String = "Wrist.L"
@export var right_wrist_bone: String = "Wrist.R"

@export_group("Wrist Rotation")

@export var left_rotation_degrees: Vector3 = Vector3.ZERO
@export var right_rotation_degrees: Vector3 = Vector3.ZERO


func _process_modification() -> void:

	var skeleton: Skeleton3D = get_skeleton()

	if skeleton == null:
		return

	update_wrist(
		skeleton,
		left_wrist_bone,
		left_rotation_degrees
	)

	update_wrist(
		skeleton,
		right_wrist_bone,
		right_rotation_degrees
	)


func update_wrist(
	skeleton: Skeleton3D,
	bone_name: String,
	rotation_offset: Vector3
) -> void:

	var bone_id: int = skeleton.find_bone(bone_name)

	if bone_id == -1:
		return

	# Recover the original local wrist orientation.
	var rest_rotation: Quaternion = (
		skeleton.get_bone_rest(bone_id)
		.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	# Allow independent wrist rotation.
	var offset_radians: Vector3 = (
		rotation_offset * PI / 180.0
	)

	var extra_rotation: Quaternion = (
		Quaternion.from_euler(offset_radians)
	)

	var final_rotation: Quaternion = (
		rest_rotation * extra_rotation
	).normalized()

	# Correct the wrist rotation after IK.
	skeleton.set_bone_pose_rotation(
		bone_id,
		final_rotation
	)
