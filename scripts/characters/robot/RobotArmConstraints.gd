
extends Node

# ==========================================
# REFERENCES
# ==========================================

@export_group("References")

@export var requested_target: Marker3D
@export var constrained_target: Marker3D
@export var working_envelope: CollisionShape3D

# ==========================================
# WORKING ENVELOPE
# ==========================================

@export_group("Working Envelope")

@export var constraints_enabled: bool = true

@export_range(0.0, 1.0, 0.001)
var boundary_margin: float = 0.0

# ==========================================
# DIAGNOSTICS
# ==========================================

@export_group("Diagnostics")

@export var print_limit_events: bool = true

var target_is_limited: bool = false

var requested_position := Vector3.ZERO
var allowed_position := Vector3.ZERO

var correction_distance: float = 0.0


func _ready() -> void:

	# Run after SecondaryMotion and DoorGesture.
	process_priority = 60

	if requested_target == null \
		or constrained_target == null \
		or working_envelope == null:

		push_error(
			"RobotArmConstraints: Missing references."
		)

		set_process(false)
		return

	if not working_envelope.shape is BoxShape3D:

		push_error(
			"RobotArmConstraints: Envelope must be a BoxShape3D."
		)

		set_process(false)
		return

	update_constraints()

	print(name, ": Working envelope initialized.")


func _process(_delta: float) -> void:

	update_constraints()


# ==========================================
# APPLY CONSTRAINTS
# ==========================================

func update_constraints() -> void:

	requested_position = requested_target.global_position

	allowed_position = requested_position

	if constraints_enabled:

		allowed_position = clamp_to_envelope(
			requested_position
		)

	# Preserve the target's requested rotation.
	var target_transform: Transform3D = (
		requested_target.global_transform
	)

	target_transform.origin = allowed_position

	constrained_target.global_transform = (
		target_transform
	)

	update_diagnostics()


# ==========================================
# WORKING ENVELOPE
# ==========================================

func clamp_to_envelope(
	world_position: Vector3
) -> Vector3:

	var box: BoxShape3D = (
		working_envelope.shape as BoxShape3D
	)

	if box == null:
		return world_position

	# Convert the requested position into
	# the box's own coordinate system.
	var local_position: Vector3 = (
		working_envelope.to_local(
			world_position
		)
	)

	var half_size: Vector3 = box.size * 0.5

	var margin: float = maxf(
		boundary_margin,
		0.0
	)

	half_size.x = maxf(
		half_size.x - margin, 0.0
	)

	half_size.y = maxf(
		half_size.y - margin, 0.0
	)

	half_size.z = maxf(
		half_size.z - margin, 0.0
	)

	# Restrict movement along each axis.
	local_position.x = clampf(
		local_position.x,
		-half_size.x,
		half_size.x
	)

	local_position.y = clampf(
		local_position.y,
		-half_size.y,
		half_size.y
	)

	local_position.z = clampf(
		local_position.z,
		-half_size.z,
		half_size.z
	)

	# Convert the allowed position back
	# into world coordinates.
	return working_envelope.to_global(
		local_position
	)


# ==========================================
# DIAGNOSTICS
# ==========================================

func update_diagnostics() -> void:

	var was_limited: bool = target_is_limited

	correction_distance = (
		requested_position.distance_to(
			allowed_position
		)
	)

	target_is_limited = (
		correction_distance > 0.001
	)

	if not print_limit_events:
		return

	if target_is_limited and not was_limited:

		print(
			name,
			": Working envelope limit reached."
		)

	elif not target_is_limited and was_limited:

		print(
			name,
			": Returned inside working envelope."
		)


# ==========================================
# PUBLIC CONTROLS
# ==========================================

func set_constraints_enabled(
	value: bool
) -> void:

	constraints_enabled = value


func is_target_limited() -> bool:

	return target_is_limited


func get_correction_distance() -> float:

	return correction_distance
