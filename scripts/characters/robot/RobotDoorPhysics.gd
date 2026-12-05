
@tool
class_name RobotDoorPhysics
extends SkeletonModifier3D

signal latch_opened
signal latch_closed

# ==========================================
# HINGE SETTINGS
# ==========================================

@export_group("Door Hinge")

@export var door_bone: String = "Door_Hinge"
@export var hinge_axis := Vector3.UP

@export var closed_angle: float = 0.0
@export var open_angle: float = 100.0

# ==========================================
# MANUAL CONTROL
# ==========================================

@export_group("Manual Control")

@export var manual_control: bool = false

@export_range(0.0, 1.0, 0.01)
var manual_open_amount: float = 0.0

# ==========================================
# AUTOMATIC LATCH
# ==========================================

@export_group("Automatic Latch")

@export var automatic_release: bool = true

@export var release_threshold: float = 12.0
@export var opening_impulse: float = 3.5
@export var latch_cooldown: float = 3.0

# ==========================================
# SPRING PHYSICS
# ==========================================

@export_group("Spring Physics")

@export var spring_stiffness: float = 18.0
@export var spring_damping: float = 3.5

@export var movement_reaction: float = 0.06
@export var velocity_smoothing: float = 10.0

@export_range(0.0, 0.9, 0.01)
var bounce_strength: float = 0.35

# ==========================================
# REFERENCES
# ==========================================

@export_group("References")

@export var motion_source: Node3D

# ==========================================
# INTERNAL VARIABLES
# ==========================================

# Normalised opening:
# 0 = Closed
# 1 = Fully open

var opening: float = 0.0
var opening_velocity: float = 0.0

var latched: bool = true
var cooldown_remaining: float = 0.0

var previous_position := Vector3.ZERO
var smoothed_velocity := Vector3.ZERO

var acceleration_strength: float = 0.0
var initialized: bool = false


func _ready() -> void:

	if Engine.is_editor_hint():
		return

	# Process after the flight controller.
	process_priority = 40

	if motion_source == null:

		motion_source = find_parent(
			"HoverMotion"
		) as Node3D

	if motion_source == null:
		motion_source = get_skeleton()

	if manual_control:

		opening = clampf(
			manual_open_amount,
			0.0,
			1.0
		)

		latched = false

	else:

		opening = 0.0
		latched = true

	# Avoid opening immediately on spawning.
	cooldown_remaining = 0.75


# ==========================================
# FRAME UPDATE
# ==========================================

func _process(delta: float) -> void:

	if Engine.is_editor_hint():
		return

	if not active:
		initialized = false
		return

	if delta <= 0.0:
		return

	if not is_instance_valid(motion_source):
		return

	measure_movement(delta)

	cooldown_remaining = maxf(
		cooldown_remaining - delta,
		0.0
	)

	if manual_control:

		latched = false

		update_spring(
			clampf(manual_open_amount, 0.0, 1.0),
			0.0,
			delta
		)

		return

	# Check whether movement knocks the latch open.
	if latched:

		if automatic_release \
			and cooldown_remaining <= 0.0 \
			and acceleration_strength >= release_threshold:

			release_door()

		else:

			opening = 0.0
			opening_velocity = 0.0
			return

	# Flight movement pushes against the loose door.
	var movement_force: float = (
		minf(acceleration_strength, 60.0)
		* movement_reaction
	)

	# The spring naturally pulls the door closed.
	update_spring(
		0.0,
		movement_force,
		delta
	)

	# Re-engage the latch when the door settles.
	if opening <= 0.005 \
		and absf(opening_velocity) < 0.08:

		opening = 0.0
		opening_velocity = 0.0
		latched = true
		cooldown_remaining = latch_cooldown

		latch_closed.emit()


# ==========================================
# MEASURE ROBOT MOVEMENT
# ==========================================

func measure_movement(delta: float) -> void:

	var current_position: Vector3 = (
		motion_source.global_position
	)

	if not initialized or delta > 0.15:

		previous_position = current_position
		smoothed_velocity = Vector3.ZERO
		acceleration_strength = 0.0
		initialized = true
		return

	var displacement: Vector3 = (
		current_position - previous_position
	)

	previous_position = current_position

	# Ignore teleports.
	if displacement.length() > 3.0:

		smoothed_velocity = Vector3.ZERO
		acceleration_strength = 0.0
		return

	var raw_velocity: Vector3 = displacement / delta
	var old_velocity: Vector3 = smoothed_velocity

	smoothed_velocity = smoothed_velocity.lerp(
		raw_velocity,
		1.0 - exp(-velocity_smoothing * delta)
	)

	var acceleration: Vector3 = (
		smoothed_velocity - old_velocity
	) / delta

	acceleration_strength = acceleration.length()


# ==========================================
# DOOR SPRING SIMULATION
# ==========================================

func update_spring(
	target: float,
	external_force: float,
	delta: float
) -> void:

	var remaining: float = minf(delta, 0.1)

	while remaining > 0.0:

		var step: float = minf(
			remaining,
			1.0 / 120.0
		)

		# Spring force and damping.
		var force: float = (
			(target - opening) * spring_stiffness
			- opening_velocity * spring_damping
			+ external_force
		)

		opening_velocity += force * step
		opening += opening_velocity * step

		# Closed mechanical stop.
		if opening < 0.0:

			opening = 0.0

			if manual_control \
				or absf(opening_velocity) < 0.12:

				opening_velocity = 0.0

			else:

				opening_velocity = (
					absf(opening_velocity)
					* bounce_strength
				)

		# Fully open mechanical stop.
		elif opening > 1.0:

			opening = 1.0

			if manual_control:

				opening_velocity = 0.0

			else:

				opening_velocity = (
					-absf(opening_velocity)
					* bounce_strength
				)

		remaining -= step


# ==========================================
# APPLY HINGE ROTATION
# ==========================================

func _process_modification() -> void:

	var skeleton: Skeleton3D = get_skeleton()

	if skeleton == null:
		return

	var bone_id: int = skeleton.find_bone(
		door_bone
	)

	if bone_id == -1:
		return

	if hinge_axis.length_squared() < 0.0001:
		return

	var amount: float = opening

	# Preview the door directly in the editor.
	if Engine.is_editor_hint():

		amount = 0.0

		if manual_control:
			amount = manual_open_amount

	var angle: float = lerpf(
		closed_angle,
		open_angle,
		clampf(amount, 0.0, 1.0)
	)

	# Preserve the original hinge orientation.
	var rest_rotation: Quaternion = (
		skeleton.get_bone_rest(bone_id)
		.basis.orthonormalized()
		.get_rotation_quaternion()
	)

	var hinge_rotation := Quaternion(
		hinge_axis.normalized(),
		deg_to_rad(angle)
	)

	var final_rotation: Quaternion = (
		rest_rotation * hinge_rotation
	).normalized()

	skeleton.set_bone_pose_rotation(
		bone_id,
		final_rotation
	)


# ==========================================
# PUBLIC ANIMATION CONTROLS
# ==========================================

func open_door(amount: float = 1.0) -> void:

	manual_control = true

	manual_open_amount = clampf(
		amount,
		0.0,
		1.0
	)


func close_door() -> void:

	manual_control = true
	manual_open_amount = 0.0


func release_door() -> void:

	var was_latched: bool = latched

	manual_control = false
	latched = false

	opening_velocity = maxf(
		opening_velocity,
		opening_impulse
	)

	cooldown_remaining = latch_cooldown

	if was_latched:
		latch_opened.emit()


func resume_automatic() -> void:

	manual_control = false


func set_automatic_release(value: bool) -> void:

	automatic_release = value


func is_door_closed() -> bool:

	return opening <= 0.005


func is_door_latched() -> bool:

	return latched
