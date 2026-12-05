
@tool
class_name RobotArmJointLimits
extends SkeletonModifier3D

# ==========================================
# REFERENCES
# ==========================================

@export_group("References")

@export var hand_target: Marker3D

@export var shoulder_bone: String = "Arm1.R"
@export var arm_2_bone: String = "Arm2.R"
@export var arm_3_bone: String = "Arm3.R"
@export var arm_4_bone: String = "Arm4.R"
@export var wrist_bone: String = "Wrist.R"

# ==========================================
# JOINT LIMITS
# ==========================================

@export_group("Joint Limits")

@export var limits_enabled: bool = true

@export_range(0.0, 180.0, 1.0)
var shoulder_max_bend: float = 85.0

@export_range(0.0, 180.0, 1.0)
var arm_2_max_bend: float = 55.0

@export_range(0.0, 180.0, 1.0)
var arm_3_max_bend: float = 55.0

@export_range(0.0, 180.0, 1.0)
var arm_4_max_bend: float = 55.0

# ==========================================
# SOLVER SETTINGS
# ==========================================

@export_group("Solver")

@export_range(1, 64, 1)
var solver_iterations: int = 24

@export var target_tolerance: float = 0.005

# ==========================================
# DIAGNOSTICS
# ==========================================

var joint_limit_active: bool = false
var target_error: float = 0.0
var actual_bend_angles := Vector4.ZERO

# ==========================================
# MAIN MODIFIER
# ==========================================

func _process_modification() -> void:

	if Engine.is_editor_hint():
		return

	if not limits_enabled:
		joint_limit_active = false
		return

	if not is_instance_valid(hand_target):
		return

	var skeleton: Skeleton3D = get_skeleton()

	if skeleton == null:
		return

	var names: Array[String] = [
		shoulder_bone,
		arm_2_bone,
		arm_3_bone,
		arm_4_bone,
		wrist_bone
	]

	var ids: Array[int] = []

	for bone_name in names:

		var id: int = skeleton.find_bone(bone_name)

		if id == -1:
			return

		ids.append(id)

	# Confirm that the bones form a direct chain.
	for i in range(1, ids.size()):

		if skeleton.get_bone_parent(ids[i]) != ids[i - 1]:
			return

	# Read the existing IK solution.
	var poses: Array[Transform3D] = []
	var points := PackedVector3Array()

	for id in ids:

		var pose: Transform3D = (
			skeleton.get_bone_global_pose(id)
		)

		poses.append(pose)
		points.append(pose.origin)

	var original_points: PackedVector3Array = \
		points.duplicate()

	var lengths := PackedFloat32Array()

	var original_directions := PackedVector3Array()

	for i in range(4):

		var segment: Vector3 = (
			points[i + 1] - points[i]
		)

		var length: float = segment.length()

		if length < 0.00001:
			return

		lengths.append(length)
		original_directions.append(
			segment.normalized()
		)

	var limits := PackedFloat32Array([
		deg_to_rad(shoulder_max_bend),
		deg_to_rad(arm_2_max_bend),
		deg_to_rad(arm_3_max_bend),
		deg_to_rad(arm_4_max_bend)
	])

	var root_position: Vector3 = points[0]

	var goal: Vector3 = skeleton.to_local(
		hand_target.global_position
	)

	var shoulder_direction: Vector3 = \
		get_shoulder_direction(skeleton, ids)

	if shoulder_direction.length_squared() < 0.00001:
		return

	# Determine if the original IK solution
	# already respects all of our constraints.
	joint_limit_active = false

	var reference: Vector3 = shoulder_direction

	for i in range(4):

		var angle: float = reference.angle_to(
			original_directions[i]
		)

		if angle > limits[i] + 0.0001:
			joint_limit_active = true

		reference = original_directions[i]

	# Preserve the existing IK solution
	# whenever it is already valid.
	if not joint_limit_active:

		target_error = points[4].distance_to(goal)

		update_bend_diagnostics(
			points,
			shoulder_direction
		)

		return

	# Create an initial valid constrained solution.
	forward_pass(
		points,
		root_position,
		shoulder_direction,
		lengths,
		limits,
		original_directions
	)

	var best_points: PackedVector3Array = \
		points.duplicate()

	var best_error: float = (
		points[4].distance_to(goal)
	)

	# Repeatedly refine the solution.
	# Every forward pass enforces joint limits.
	for iteration in range(solver_iterations):

		if best_error <= target_tolerance:
			break

		points[4] = goal

		# Backwards FABRIK pass.
		for i in range(3, -1, -1):

			var direction: Vector3 = (
				points[i] - points[i + 1]
			)

			if direction.length_squared() < 0.000001:

				direction = -original_directions[i]

			direction = direction.normalized()

			points[i] = (
				points[i + 1]
				+ direction * lengths[i]
			)

		# Forwards constrained pass.
		forward_pass(
			points,
			root_position,
			shoulder_direction,
			lengths,
			limits,
			original_directions
		)

		var error: float = (
			points[4].distance_to(goal)
		)

		if error < best_error:

			best_error = error
			best_points = points.duplicate()

	# Apply the best valid solution.
	for i in range(4):

		var old_direction: Vector3 = (
			original_points[i + 1]
			- original_points[i]
		).normalized()

		var new_direction: Vector3 = (
			best_points[i + 1]
			- best_points[i]
		).normalized()

		var rotation := Quaternion(
			old_direction,
			new_direction
		)

		var new_basis: Basis = (
			Basis(rotation) * poses[i].basis
		)

		var new_pose := Transform3D(
			new_basis,
			best_points[i]
		)

		skeleton.set_bone_global_pose(
			ids[i],
			new_pose
		)

	# Move the wrist to the solved endpoint.
	# The existing wrist modifier will control
	# its independent rotation afterwards.
	var wrist_pose: Transform3D = poses[4]

	wrist_pose.origin = best_points[4]

	skeleton.set_bone_global_pose(
		ids[4],
		wrist_pose
	)

	target_error = best_error

	update_bend_diagnostics(
		best_points,
		shoulder_direction
	)


# ==========================================
# SHOULDER REST DIRECTION
# ==========================================

func get_shoulder_direction(
	skeleton: Skeleton3D,
	ids: Array[int]
) -> Vector3:

	var shoulder_rest: Transform3D = (
		skeleton.get_bone_rest(ids[0])
	)

	var child_rest: Transform3D = (
		skeleton.get_bone_rest(ids[1])
	)

	var direction: Vector3 = (
		shoulder_rest.basis
		* child_rest.origin
	)

	var parent_id: int = (
		skeleton.get_bone_parent(ids[0])
	)

	if parent_id != -1:

		var parent_pose: Transform3D = (
			skeleton.get_bone_global_pose(
				parent_id
			)
		)

		direction = (
			parent_pose.basis * direction
		)

	return direction.normalized()


# ==========================================
# CONSTRAINED FORWARD PASS
# ==========================================

func forward_pass(
	points: PackedVector3Array,
	root_position: Vector3,
	shoulder_direction: Vector3,
	lengths: PackedFloat32Array,
	limits: PackedFloat32Array,
	original_directions: PackedVector3Array
) -> void:

	points[0] = root_position

	var reference: Vector3 = shoulder_direction

	for i in range(4):

		var desired: Vector3 = (
			points[i + 1] - points[i]
		)

		if desired.length_squared() < 0.000001:

			desired = original_directions[i]

		desired = desired.normalized()

		var permitted: Vector3 = limit_direction(
			reference,
			desired,
			limits[i],
			original_directions[i]
		)

		points[i + 1] = (
			points[i]
			+ permitted * lengths[i]
		)

		reference = permitted


# ==========================================
# LIMIT DIRECTION TO A CONE
# ==========================================

func limit_direction(
	reference: Vector3,
	desired: Vector3,
	maximum_angle: float,
	fallback: Vector3
) -> Vector3:

	reference = reference.normalized()
	desired = desired.normalized()

	var dot_product: float = clampf(
		reference.dot(desired),
		-1.0,
		1.0
	)

	if dot_product >= cos(maximum_angle):
		return desired

	# Find the direction around the cone.
	var perpendicular: Vector3 = (
		desired
		- reference * dot_product
	)

	# Handle a bone pointing exactly backwards.
	if perpendicular.length_squared() < 0.000001:

		perpendicular = (
			fallback
			- reference * fallback.dot(reference)
		)

	if perpendicular.length_squared() < 0.000001:

		perpendicular = reference.cross(
			Vector3.UP
		)

	if perpendicular.length_squared() < 0.000001:

		perpendicular = reference.cross(
			Vector3.RIGHT
		)

	perpendicular = perpendicular.normalized()

	# Return the nearest permitted direction.
	return (
		reference * cos(maximum_angle)
		+ perpendicular * sin(maximum_angle)
	).normalized()


# ==========================================
# DIAGNOSTICS
# ==========================================

func update_bend_diagnostics(
	points: PackedVector3Array,
	shoulder_direction: Vector3
) -> void:

	var reference: Vector3 = shoulder_direction

	for i in range(4):

		var direction: Vector3 = (
			points[i + 1] - points[i]
		).normalized()

		actual_bend_angles[i] = rad_to_deg(
			reference.angle_to(direction)
		)

		reference = direction
