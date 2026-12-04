
extends Node

# ==========================================
# REFERENCES
# ==========================================

@export_group("References")

@export var left_hand: Marker3D
@export var right_hand: Marker3D
@export var head_target: Marker3D

# Optional - automatically finds HoverMotion.
@export var motion_source: Node3D

# ==========================================
# IDLE ANIMATION
# ==========================================

@export_group("Idle Animation")

@export var enabled: bool = true

@export var arm_idle_amplitude: float = 0.025
@export var arm_idle_frequency: float = 0.45

@export var neck_idle_amplitude: float = 0.008
@export var neck_idle_frequency: float = 0.35

# ==========================================
# MOVEMENT REACTION
# ==========================================

@export_group("Movement Reaction")

@export var arm_reaction: float = 1.0
@export var neck_reaction: float = 0.25

@export var velocity_drag: float = 0.035
@export var acceleration_drag: float = 0.015

@export var maximum_offset: float = 0.18
@export var velocity_smoothing: float = 10.0

# ==========================================
# SPRING PHYSICS
# ==========================================

@export_group("Spring Physics")

@export var spring_stiffness: float = 45.0
@export var spring_damping: float = 9.0

# ==========================================
# INTERNAL VARIABLES
# ==========================================

var skeleton: Skeleton3D

var left_idle_position: Vector3
var right_idle_position: Vector3
var head_idle_position: Vector3

var previous_position: Vector3
var smoothed_velocity := Vector3.ZERO

var spring_offset := Vector3.ZERO
var spring_velocity := Vector3.ZERO

var elapsed_time: float = 0.0
var initialized: bool = false


func _ready() -> void:

	skeleton = get_parent() as Skeleton3D

	if skeleton == null:
		push_error(
			"SecondaryMotion must be a child of Skeleton3D."
		)
		set_process(false)
		return

	if motion_source == null:
		motion_source = find_parent(
			"HoverMotion"
		) as Node3D

	if motion_source == null:
		motion_source = skeleton

	if left_hand == null:
		left_hand = skeleton.get_node_or_null(
			"Hand_Target_L"
		) as Marker3D

	if right_hand == null:
		right_hand = skeleton.get_node_or_null(
			"Hand_Target_R"
		) as Marker3D

	if head_target == null:
		head_target = skeleton.get_node_or_null(
			"Head_Target"
		) as Marker3D

	capture_idle_pose()

	# Update after the main flight controller.
	process_priority = 20


func _process(delta: float) -> void:

	if delta <= 0.0:
		return

	if not enabled:
		initialized = false
		spring_offset = Vector3.ZERO
		spring_velocity = Vector3.ZERO
		smoothed_velocity = Vector3.ZERO
		return

	var current_position: Vector3 = (
		motion_source.global_position
	)

	# Prevent a large reaction on the first frame.
	if not initialized:
		previous_position = current_position
		initialized = true
		return

	# Ignore unusually large frame gaps.
	if delta > 0.15:
		previous_position = current_position
		smoothed_velocity = Vector3.ZERO
		spring_velocity = Vector3.ZERO
		return

	elapsed_time += delta

	# Measure the robot's actual movement.
	var raw_velocity: Vector3 = (
		current_position - previous_position
	) / delta

	previous_position = current_position

	var old_velocity: Vector3 = smoothed_velocity

	smoothed_velocity = smoothed_velocity.lerp(
		raw_velocity,
		1.0 - exp(-velocity_smoothing * delta)
	)

	# Calculate acceleration.
	var acceleration: Vector3 = (
		smoothed_velocity - old_velocity
	) / delta

	# Movement creates lag in the opposite direction.
	var world_lag: Vector3 = (
		-smoothed_velocity * velocity_drag
		-acceleration * acceleration_drag
	)

	# Convert world movement into skeleton space.
	var local_lag: Vector3 = (
		skeleton.global_transform.basis.inverse()
		* world_lag
	)

	local_lag = local_lag.limit_length(
		maximum_offset
	)

	update_spring(local_lag, delta)
	update_targets()


# ==========================================
# SPRING SIMULATION
# ==========================================

func update_spring(
	target: Vector3,
	delta: float
) -> void:

	var remaining: float = delta

	# Small simulation steps improve stability.
	while remaining > 0.0:

		var step: float = minf(
			remaining,
			1.0 / 120.0
		)

		var force: Vector3 = (
			(target - spring_offset)
			* spring_stiffness
			- spring_velocity
			* spring_damping
		)

		spring_velocity += force * step
		spring_offset += spring_velocity * step

		remaining -= step

	spring_offset = spring_offset.limit_length(
		maximum_offset
	)


# ==========================================
# IK TARGET MOVEMENT
# ==========================================

func update_targets() -> void:

	if left_hand != null:

		left_hand.position = (
			left_idle_position
			+ get_arm_idle_offset(0.0)
			+ spring_offset * arm_reaction
		)

	if right_hand != null:

		right_hand.position = (
			right_idle_position
			+ get_arm_idle_offset(2.5)
			+ spring_offset * arm_reaction
		)

	if head_target != null:

		var neck_time: float = (
			elapsed_time
			* TAU
			* neck_idle_frequency
		)

		var neck_idle := Vector3(
			sin(neck_time * 0.7),
			sin(neck_time),
			cos(neck_time * 0.6)
		) * neck_idle_amplitude

		head_target.position = (
			head_idle_position
			+ neck_idle
			+ spring_offset * neck_reaction
		)


func get_arm_idle_offset(
	phase: float
) -> Vector3:

	var time: float = (
		elapsed_time
		* TAU
		* arm_idle_frequency
		+ phase
	)

	return Vector3(
		sin(time * 0.73) * 0.5,
		sin(time),
		cos(time * 0.61) * 0.6
	) * arm_idle_amplitude


# ==========================================
# POSE CONTROLS
# ==========================================

func capture_idle_pose() -> void:

	if left_hand != null:
		left_idle_position = left_hand.position

	if right_hand != null:
		right_idle_position = right_hand.position

	if head_target != null:
		head_idle_position = head_target.position


func set_idle_pose(
	left_position: Vector3,
	right_position: Vector3,
	neck_position: Vector3
) -> void:

	left_idle_position = left_position
	right_idle_position = right_position
	head_idle_position = neck_position


func set_secondary_motion(value: bool) -> void:

	enabled = value
