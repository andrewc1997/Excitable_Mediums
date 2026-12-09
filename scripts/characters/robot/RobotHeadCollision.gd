@tool
class_name RobotHeadCollision
extends SkeletonModifier3D

# ============================================================
# REFERENCES
# ============================================================

@export_group("References")

@export var body_exclusion: CollisionShape3D
@export var head_exclusion: CollisionShape3D


# ============================================================
# COLLISION SETTINGS
# ============================================================

@export_group("Collision Settings")

@export var collision_enabled: bool = true

@export_range(0.0, 0.1, 0.001)
var clearance: float = 0.005

@export_range(1, 32, 1)
var search_steps: int = 8

@export_range(1, 24, 1)
var search_iterations: int = 12


# ============================================================
# DEBUGGING
# ============================================================

@export_group("Debug")

@export var print_collision_events: bool = true

var collision_limited: bool = false
var collision_unresolved: bool = false
var correction_degrees: float = 0.0


# ============================================================
# INTERNAL STATE
# ============================================================

var skeleton: Skeleton3D

var body_attachment: BoneAttachment3D
var head_attachment: BoneAttachment3D

var body_bone_id: int = -1
var head_bone_id: int = -1

var neutral_relative_rotation := Quaternion.IDENTITY
var last_safe_relative_rotation := Quaternion.IDENTITY

var has_safe_rotation: bool = false
var initialization_attempted: bool = false
var initialized: bool = false


# ============================================================
# INITIALISATION
# ============================================================

func initialize_collision() -> bool:
	skeleton = get_skeleton()

	if skeleton == null:
		push_error("HeadCollision: Skeleton not found.")
		return false

	if body_exclusion == null or head_exclusion == null:
		push_error("HeadCollision: Missing exclusion references.")
		return false

	if not body_exclusion.shape is BoxShape3D:
		push_error("HeadCollision: Body must use BoxShape3D.")
		return false

	if not head_exclusion.shape is BoxShape3D:
		push_error("HeadCollision: Head must use BoxShape3D.")
		return false

	body_attachment = (
		body_exclusion.get_parent().get_parent()
		as BoneAttachment3D
	)

	head_attachment = (
		head_exclusion.get_parent().get_parent()
		as BoneAttachment3D
	)

	if body_attachment == null or head_attachment == null:
		push_error("HeadCollision: Invalid attachment hierarchy.")
		return false

	body_bone_id = skeleton.find_bone(
		body_attachment.bone_name
	)

	head_bone_id = skeleton.find_bone(
		head_attachment.bone_name
	)

	if body_bone_id == -1 or head_bone_id == -1:
		push_error("HeadCollision: Required bones not found.")
		return false

	# Store the original head orientation relative
	# to the body, rather than the game world.

	var body_rest := skeleton.get_bone_global_rest(
		body_bone_id
	)

	var head_rest := skeleton.get_bone_global_rest(
		head_bone_id
	)

	var body_rotation := (
		body_rest.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	var head_rotation := (
		head_rest.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	neutral_relative_rotation = (
		body_rotation.inverse() * head_rotation
	).normalized()

	last_safe_relative_rotation = neutral_relative_rotation

	print("HeadCollision: Initialized successfully.")
	print("HeadCollision: Body bone = ", body_attachment.bone_name)
	print("HeadCollision: Head bone = ", head_attachment.bone_name)

	return true


# ============================================================
# SKELETON MODIFIER
# ============================================================

func _process_modification() -> void:
	if Engine.is_editor_hint():
		return

	if not collision_enabled:
		has_safe_rotation = false
		correction_degrees = 0.0
		update_collision_state(false, false)
		return

	if not initialization_attempted:
		initialization_attempted = true
		initialized = initialize_collision()

	if not initialized:
		return

	# Read the actual poses after the neck IK.
	var body_pose := skeleton.get_bone_global_pose(
		body_bone_id
	)

	var head_pose := skeleton.get_bone_global_pose(
		head_bone_id
	)

	var body_rotation := (
		body_pose.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	var requested_rotation := (
		head_pose.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	# Construct the exclusion boxes using the
	# current bone poses and their local offsets.

	var body_box := body_pose * get_shape_offset(
		body_exclusion
	)

	var head_offset := get_shape_offset(
		head_exclusion
	)

	var body_size: Vector3 = (
		body_exclusion.shape as BoxShape3D
	).size

	var head_size: Vector3 = (
		head_exclusion.shape as BoxShape3D
	).size

	# Preserve the original head bone scale.
	var head_scale := head_pose.basis.get_scale()

	var neutral_rotation := (
		body_rotation * neutral_relative_rotation
	).normalized()

	var safe_rotation := neutral_rotation

	# Prefer the previously accepted rotation
	# to keep collision-limited motion continuous.
	if has_safe_rotation:
		safe_rotation = (
			body_rotation * last_safe_relative_rotation
		).normalized()

	var safe_is_clear := rotation_is_clear(
		safe_rotation,
		head_pose.origin,
		head_scale,
		head_offset,
		head_size,
		body_box,
		body_size
	)

	# If the previous rotation is no longer safe,
	# attempt to recover using the neutral pose.
	if not safe_is_clear:
		safe_rotation = neutral_rotation

		safe_is_clear = rotation_is_clear(
			safe_rotation,
			head_pose.origin,
			head_scale,
			head_offset,
			head_size,
			body_box,
			body_size
		)

	# If necessary, check whether the requested
	# rotation itself provides a safe recovery.
	if not safe_is_clear:
		safe_is_clear = rotation_is_clear(
			requested_rotation,
			head_pose.origin,
			head_scale,
			head_offset,
			head_size,
			body_box,
			body_size
		)

		if safe_is_clear:
			safe_rotation = requested_rotation

	# Rotation alone cannot resolve every collision.
	# Do not move the head away from its neck joint.
	if not safe_is_clear:
		apply_head_rotation(
			neutral_rotation,
			head_pose.origin,
			head_scale
		)

		has_safe_rotation = false

		correction_degrees = rad_to_deg(
			requested_rotation.angle_to(neutral_rotation)
		)

		update_collision_state(true, true)
		return

	# Find the furthest permitted rotation along
	# the path towards the requested orientation.
	var permitted_rotation := find_permitted_rotation(
		safe_rotation,
		requested_rotation,
		head_pose.origin,
		head_scale,
		head_offset,
		head_size,
		body_box,
		body_size
	)

	correction_degrees = rad_to_deg(
		requested_rotation.angle_to(permitted_rotation)
	)

	var limited := correction_degrees > 0.01

	if limited:
		apply_head_rotation(
			permitted_rotation,
			head_pose.origin,
			head_scale
		)

	# Store the safe orientation relative to the body.
	last_safe_relative_rotation = (
		body_rotation.inverse() * permitted_rotation
	).normalized()

	has_safe_rotation = true

	update_collision_state(limited, false)


# ============================================================
# ROTATION SEARCH
# ============================================================

func find_permitted_rotation(
	start: Quaternion,
	requested: Quaternion,
	head_position: Vector3,
	head_scale: Vector3,
	head_offset: Transform3D,
	head_size: Vector3,
	body_box: Transform3D,
	body_size: Vector3
) -> Quaternion:

	if start.angle_to(requested) < 0.00001:
		return requested

	var lower: float = 0.0
	var upper: float = 1.0

	var blocked: bool = false
	var steps: int = maxi(search_steps, 1)

	# Sample the path from the previous safe
	# orientation towards the requested one.
	for i in range(1, steps + 1):
		var weight: float = float(i) / float(steps)

		var candidate := start.slerp(
			requested,
			weight
		).normalized()

		if rotation_is_clear(
			candidate,
			head_position,
			head_scale,
			head_offset,
			head_size,
			body_box,
			body_size
		):
			lower = weight

		else:
			upper = weight
			blocked = true
			break

	if not blocked:
		return requested

	# Binary search to approach the collision
	# boundary without entering the body.
	for i in range(search_iterations):
		var middle: float = (lower + upper) * 0.5

		var candidate := start.slerp(
			requested,
			middle
		).normalized()

		if rotation_is_clear(
			candidate,
			head_position,
			head_scale,
			head_offset,
			head_size,
			body_box,
			body_size
		):
			lower = middle

		else:
			upper = middle

	return start.slerp(
		requested,
		lower
	).normalized()


# ============================================================
# HEAD POSE HELPERS
# ============================================================

func get_shape_offset(
	shape_node: CollisionShape3D
) -> Transform3D:

	# BoneAttachment3D
	#   Area3D
	#     CollisionShape3D
	#
	# We need the offset from the bone itself,
	# not the previous frame's attachment pose.

	var area := shape_node.get_parent() as Node3D

	return area.transform * shape_node.transform


func rotation_is_clear(
	head_rotation: Quaternion,
	head_position: Vector3,
	head_scale: Vector3,
	head_offset: Transform3D,
	head_size: Vector3,
	body_box: Transform3D,
	body_size: Vector3
) -> bool:

	var candidate_basis := (
		Basis(head_rotation)
		* Basis.from_scale(head_scale)
	)

	var candidate_pose := Transform3D(
		candidate_basis,
		head_position
	)

	var candidate_box := candidate_pose * head_offset

	return not boxes_intersect(
		body_box,
		body_size,
		candidate_box,
		head_size
	)


func apply_head_rotation(
	head_rotation: Quaternion,
	head_position: Vector3,
	head_scale: Vector3
) -> void:

	var corrected_basis := (
		Basis(head_rotation)
		* Basis.from_scale(head_scale)
	)

	var corrected_pose := Transform3D(
		corrected_basis,
		head_position
	)

	skeleton.set_bone_global_pose(
		head_bone_id,
		corrected_pose
	)


# ============================================================
# BOX COLLISION DETECTION
# ============================================================

func boxes_intersect(
	box_a: Transform3D,
	size_a: Vector3,
	box_b: Transform3D,
	size_b: Vector3
) -> bool:

	var half_a := size_a * 0.5
	var half_b := size_b * 0.5

	# Half-edge vectors in skeleton space.
	# These preserve the orientation and scale
	# of both exclusion boxes.
	var edges_a: Array[Vector3] = [
		box_a.basis.x * half_a.x,
		box_a.basis.y * half_a.y,
		box_a.basis.z * half_a.z
	]

	var edges_b: Array[Vector3] = [
		box_b.basis.x * half_b.x,
		box_b.basis.y * half_b.y,
		box_b.basis.z * half_b.z
	]

	var difference := box_b.origin - box_a.origin

	# Separating Axis Theorem:
	# Test both sets of face normals and the
	# cross products of every pair of edges.

	var axes: Array[Vector3] = []

	for i in range(3):
		var j: int = (i + 1) % 3
		var k: int = (i + 2) % 3

		axes.append(
			edges_a[j].normalized().cross(
				edges_a[k].normalized()
			)
		)

		axes.append(
			edges_b[j].normalized().cross(
				edges_b[k].normalized()
			)
		)

	for i in range(3):
		for j in range(3):
			axes.append(
				edges_a[i].normalized().cross(
					edges_b[j].normalized()
				)
			)

	for axis in axes:
		if axis.length_squared() < 0.00000001:
			continue

		var direction := axis.normalized()

		var radius_a := projection_radius(
			edges_a,
			direction
		)

		var radius_b := projection_radius(
			edges_b,
			direction
		)

		var distance := absf(
			difference.dot(direction)
		)

		# A separating axis means the two
		# boxes do not overlap.
		if distance >= (
			radius_a + radius_b + maxf(clearance, 0.0)
		):
			return false

	# No separating axis was found.
	return true


func projection_radius(
	edges: Array[Vector3],
	axis: Vector3
) -> float:

	return (
		absf(edges[0].dot(axis))
		+ absf(edges[1].dot(axis))
		+ absf(edges[2].dot(axis))
	)


# ============================================================
# DIAGNOSTICS
# ============================================================

func update_collision_state(
	limited: bool,
	unresolved: bool
) -> void:

	if print_collision_events:
		if limited and not collision_limited:
			print("HeadCollision: Rotation restricted.")

		elif not limited and collision_limited:
			print("HeadCollision: Rotation unrestricted.")

		if unresolved and not collision_unresolved:
			print(
				"HeadCollision: Rotation alone cannot "
				+ "resolve collision. Neck position may need correction."
			)

	collision_limited = limited
	collision_unresolved = unresolved


# ============================================================
# PUBLIC CONTROLS
# ============================================================

func set_collision_enabled(value: bool) -> void:
	collision_enabled = value


func is_collision_limited() -> bool:
	return collision_limited


func get_correction_degrees() -> float:
	return correction_degrees
