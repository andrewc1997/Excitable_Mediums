class_name RobotSecondaryMotion
extends Node

# ============================================================
# REFERENCES
# ============================================================

@export_group("References")

@export var left_hand: Marker3D
@export var right_hand: Marker3D
@export var head_target: Marker3D

@export var motion_source: Node3D

# ============================================================
# IDLE ANIMATION
# ============================================================

@export_group("Idle Animation")

@export var enabled: bool = true

@export var arm_idle_amplitude: float = 0.025
@export var arm_idle_frequency: float = 0.45

@export var neck_idle_amplitude: float = 0.008
@export var neck_idle_frequency: float = 0.35

# ============================================================
# MOVEMENT REACTION
# ============================================================

@export_group("Movement Reaction")

@export var arm_reaction: float = 1.0
@export var neck_reaction: float = 0.25

@export var velocity_drag: float = 0.035
@export var acceleration_drag: float = 0.015

@export var maximum_offset: float = 0.18
@export var velocity_smoothing: float = 10.0

# ============================================================
# SPRING PHYSICS
# ============================================================

@export_group("Spring Physics")

@export var spring_stiffness: float = 45.0
@export var spring_damping: float = 9.0

# ============================================================
# EMOTIONAL GESTURES
# ============================================================

@export_group("Emotional Gestures")

@export var emotion_gestures_enabled: bool = true
@export var maximum_emotion_offset: float = 0.12

@export_subgroup("Excited")

@export var excited_arm_multiplier: float = 1.6
@export var excited_frequency_multiplier: float = 1.5
@export var excited_neck_multiplier: float = 1.8

@export var excited_gesture_amplitude: float = 0.055
@export var excited_gesture_frequency: float = 0.85

@export_subgroup("Angry")

@export var angry_arm_multiplier: float = 0.7
@export var angry_frequency_multiplier: float = 0.8

@export var angry_guard_inward: float = 0.045
@export var angry_guard_lift: float = 0.045

@export var angry_gesture_amplitude: float = 0.035
@export var angry_gesture_frequency: float = 0.6

# ============================================================
# INTERNAL STATE
# ============================================================

var skeleton: Skeleton3D

var left_idle_position: Vector3
var right_idle_position: Vector3
var head_idle_position: Vector3

var left_base_position: Vector3
var right_base_position: Vector3

var previous_position: Vector3
var smoothed_velocity := Vector3.ZERO

var spring_offset := Vector3.ZERO
var spring_velocity := Vector3.ZERO

var elapsed_time: float = 0.0
var arm_idle_phase: float = 0.0
var neck_idle_phase: float = 0.0

var initialized: bool = false

var excited_weight: float = 0.0
var angry_weight: float = 0.0


# ============================================================
# INITIALISATION
# ============================================================

func _ready() -> void:
	skeleton = get_parent() as Skeleton3D

	if skeleton == null:
		push_error(
			"SecondaryMotion must be a child of Skeleton3D."
		)
		set_process(false)
		return

	if motion_source == null:
		motion_source = find_parent("HoverMotion") as Node3D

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

	process_priority = 20


# ============================================================
# MAIN UPDATE
# ============================================================

func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	if not enabled:
		initialized = false
		spring_offset = Vector3.ZERO
		spring_velocity = Vector3.ZERO
		smoothed_velocity = Vector3.ZERO
		return

	var current_position := motion_source.global_position

	if not initialized:
		previous_position = current_position
		initialized = true
		return

	if delta > 0.15:
		previous_position = current_position
		smoothed_velocity = Vector3.ZERO
		spring_velocity = Vector3.ZERO
		return

	elapsed_time += delta

	var frequency_multiplier := (
		1.0
		+ (excited_frequency_multiplier - 1.0) * excited_weight
		+ (angry_frequency_multiplier - 1.0) * angry_weight
	)

	arm_idle_phase += (
		delta * TAU * arm_idle_frequency
		* frequency_multiplier
	)

	neck_idle_phase += (
		delta * TAU * neck_idle_frequency
		* frequency_multiplier
	)

	var raw_velocity := (
		current_position - previous_position
	) / delta

	previous_position = current_position

	var old_velocity := smoothed_velocity

	smoothed_velocity = smoothed_velocity.lerp(
		raw_velocity,
		1.0 - exp(-velocity_smoothing * delta)
	)

	var acceleration := (
		smoothed_velocity - old_velocity
	) / delta

	var world_lag := (
		-smoothed_velocity * velocity_drag
		- acceleration * acceleration_drag
	)

	var local_lag := (
		skeleton.global_transform.basis.inverse()
		* world_lag
	)

	local_lag = local_lag.limit_length(maximum_offset)

	update_spring(local_lag, delta)
	update_targets()


# ============================================================
# SPRING SIMULATION
# ============================================================

func update_spring(
	target: Vector3,
	delta: float
) -> void:
	var remaining := delta

	while remaining > 0.0:
		var step := minf(remaining, 1.0 / 120.0)

		var force := (
			(target - spring_offset) * spring_stiffness
			- spring_velocity * spring_damping
		)

		spring_velocity += force * step
		spring_offset += spring_velocity * step

		remaining -= step

	spring_offset = spring_offset.limit_length(
		maximum_offset
	)


# ============================================================
# IK TARGET MOVEMENT
# ============================================================

func update_targets() -> void:
	if left_hand != null:
		left_base_position = (
			left_idle_position
			+ get_arm_idle_offset(0.0)
			+ spring_offset * arm_reaction
			+ get_emotion_arm_offset(
				left_idle_position,
				0.0
			)
		)

		left_hand.position = left_base_position

	if right_hand != null:
		right_base_position = (
			right_idle_position
			+ get_arm_idle_offset(2.5)
			+ spring_offset * arm_reaction
			+ get_emotion_arm_offset(
				right_idle_position,
				2.5
			)
		)

		right_hand.position = right_base_position

	if head_target != null:
		var neck_multiplier := (
			1.0
			+ (excited_neck_multiplier - 1.0) * excited_weight
		)

		var neck_idle := Vector3(
			sin(neck_idle_phase * 0.7),
			sin(neck_idle_phase),
			cos(neck_idle_phase * 0.6)
		) * neck_idle_amplitude * neck_multiplier

		head_target.position = (
			head_idle_position
			+ neck_idle
			+ spring_offset * neck_reaction
		)


func get_arm_idle_offset(phase: float) -> Vector3:
	var time := arm_idle_phase + phase

	var amplitude_multiplier := (
		1.0
		+ (excited_arm_multiplier - 1.0) * excited_weight
		+ (angry_arm_multiplier - 1.0) * angry_weight
	)

	return Vector3(
		sin(time * 0.73) * 0.5,
		sin(time),
		cos(time * 0.61) * 0.6
	) * arm_idle_amplitude * amplitude_multiplier


# ============================================================
# EMOTIONAL ARM MOVEMENT
# ============================================================

func get_emotion_arm_offset(
	rest_position: Vector3,
	phase: float
) -> Vector3:
	if not emotion_gestures_enabled:
		return Vector3.ZERO

	# Determine which side of the robot the hand occupies.
	var outward := signf(rest_position.x)

	if is_zero_approx(outward):
		outward = 1.0

	var excited_time := (
		elapsed_time * TAU
		* excited_gesture_frequency
		+ phase
	)

	# Playful, bouncy hand movements.
	var excited_offset := Vector3(
		outward * (0.5 + 0.5 * sin(excited_time * 0.7)),
		sin(excited_time),
		cos(excited_time * 0.8) * 0.25
	) * excited_gesture_amplitude

	# A guarded resting pose while angry.
	var angry_offset := Vector3(
		-outward * angry_guard_inward,
		angry_guard_lift,
		0.0
	)

	var angry_time := (
		elapsed_time * TAU
		* angry_gesture_frequency
		+ phase
	)

	# Short, deliberate movements rather than
	# constant large arm swinging.
	var gesture_pulse := pow(
		maxf(0.0, sin(angry_time)),
		8.0
	)

	angry_offset += Vector3(
		outward * gesture_pulse,
		gesture_pulse * 0.65,
		0.0
	) * angry_gesture_amplitude

	var offset := (
		excited_offset * excited_weight
		+ angry_offset * angry_weight
	)

	return offset.limit_length(
		maxf(maximum_emotion_offset, 0.0)
	)


# ============================================================
# EMOTION CONTROLS
# ============================================================

func set_emotion_weights(
	excited: float,
	angry: float
) -> void:
	excited_weight = clampf(excited, 0.0, 1.0)
	angry_weight = clampf(angry, 0.0, 1.0)


# ============================================================
# POSE CONTROLS
# ============================================================

func capture_idle_pose() -> void:
	if left_hand != null:
		left_idle_position = left_hand.position
		left_base_position = left_idle_position

	if right_hand != null:
		right_idle_position = right_hand.position
		right_base_position = right_idle_position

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


func get_base_hand_position(hand: Marker3D) -> Vector3:
	if hand == left_hand:
		return left_base_position

	if hand == right_hand:
		return right_base_position

	return hand.position


func set_secondary_motion(value: bool) -> void:
	enabled = value
