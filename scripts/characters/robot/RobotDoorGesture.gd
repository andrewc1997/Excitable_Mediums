class_name RobotDoorGesture
extends Node

# ============================================================
# ENUMS
# ============================================================

enum GestureStage {
	IDLE,
	CREAK,
	REACH,
	PUSH,
	RETRY,
	WITHDRAW,
	HOLD
}

enum DoorEmotion {
	NORMAL,
	ANGRY,
	EXCITED
}

# ============================================================
# REFERENCES
# ============================================================

@export_group("References")

@export var door: RobotDoorPhysics
@export var secondary_motion: Node
@export var head_controller: RobotHeadInertia

@export var hand_target: Marker3D
@export var door_contact: Marker3D
@export var door_approach: Marker3D
@export var door_waypoint: Marker3D

# ============================================================
# EMOTION
# ============================================================

@export_group("Emotion")

@export var door_emotion: DoorEmotion = DoorEmotion.NORMAL

@export_range(0.05, 1.0, 0.01)
var angry_recovery_threshold: float = 0.10

@export_range(0.05, 1.0, 0.01)
var excited_recovery_threshold: float = 0.65

# ============================================================
# FLIGHT RECOVERY
# ============================================================

@export_group("Flight Door Recovery")

@export var automatic_flight_recovery: bool = true

@export_range(0.05, 1.0, 0.01)
var flight_recovery_threshold: float = 0.30

@export_range(1, 5, 1)
var flight_recovery_attempts: int = 1

# ============================================================
# TALKING AND FUMBLING
# ============================================================

@export_group("Automatic Gesture")

@export var talking: bool = false
@export var automatic_fumbling: bool = true

@export var minimum_interval: float = 7.0
@export var maximum_interval: float = 15.0

@export_range(1, 5, 1)
var minimum_attempts: int = 1

@export_range(1, 5, 1)
var maximum_attempts: int = 3

# ============================================================
# DOOR INSPECTION
# ============================================================

@export_group("Door Inspection")

@export var look_down_on_first_attempt: bool = true
@export var look_down_on_last_attempt: bool = true

@export_range(0.0, 1.0, 0.01)
var final_hold_probability: float = 0.8

@export var final_hold_duration: float = 1.2

# Extra time permitted if the door has not settled.
@export var final_hold_max_extra: float = 0.75

# ============================================================
# DOOR MOVEMENT
# ============================================================

@export_group("Door Movement")

@export_range(0.0, 1.0, 0.01)
var initial_open_amount: float = 0.25

@export_range(0.0, 1.0, 0.01)
var retry_open_amount: float = 0.15

# ============================================================
# ANIMATION TIMING
# ============================================================

@export_group("Animation Timing")

@export var creak_duration: float = 1.1
@export var reach_duration: float = 1.0
@export var push_duration: float = 1.0
@export var retry_duration: float = 0.8
@export var withdraw_duration: float = 1.0

# ============================================================
# HAND MOVEMENT
# ============================================================

@export_group("Hand Movement")

@export var hand_smoothing: float = 18.0
@export var contact_tolerance: float = 0.025

@export_range(0.0, 1.0, 0.01)
var retry_retreat_amount: float = 0.45

# ============================================================
# TESTING
# ============================================================

@export_group("Testing")

@export var test_gesture: bool = false

# ============================================================
# INTERNAL STATE
# ============================================================

var stage: GestureStage = GestureStage.IDLE

var stage_elapsed: float = 0.0
var next_gesture_timer: float = 0.0

var attempts_remaining: int = 0
var attempts_total: int = 0

var original_hand_position := Vector3.ZERO
var hand_command := Vector3.ZERO
var stage_start_position := Vector3.ZERO

var hand_parent: Node3D
var references_valid: bool = false


# ============================================================
# INITIALISATION
# ============================================================

func _ready() -> void:
	process_priority = 50

	if not validate_references():
		set_process(false)
		return

	original_hand_position = hand_target.position
	hand_command = original_hand_position

	references_valid = true

	schedule_next_gesture()


func validate_references() -> bool:
	if (
		door == null
		or secondary_motion == null
		or hand_target == null
		or door_contact == null
		or door_waypoint == null
	):
		push_error("RobotDoorGesture: Missing references.")
		return false

	hand_parent = hand_target.get_parent() as Node3D

	if hand_parent == null:
		push_error("RobotDoorGesture: Invalid hand parent.")
		return false

	if head_controller == null:
		head_controller = hand_parent.get_node_or_null(
			"Head_Target"
		) as RobotHeadInertia

	if head_controller == null:
		push_warning(
			"RobotDoorGesture: Head controller not assigned."
		)

	return true


# ============================================================
# MAIN UPDATE
# ============================================================

func _process(delta: float) -> void:
	if delta <= 0.0 or not references_valid:
		return

	if test_gesture:
		test_gesture = false
		start_fumble()

	if stage == GestureStage.IDLE:
		update_automatic_gesture(delta)
		return

	stage_elapsed += delta

	var base_position := get_base_hand_position()

	var contact := hand_parent.to_local(
		door_contact.global_position
	)

	var waypoint := hand_parent.to_local(
		door_waypoint.global_position
	)

	match stage:
		GestureStage.CREAK:
			update_creak(base_position)

		GestureStage.REACH:
			update_reach(contact, waypoint, delta)

		GestureStage.PUSH:
			update_push(contact, delta)

		GestureStage.RETRY:
			update_retry(
				contact,
				waypoint,
				base_position,
				delta
			)

		GestureStage.HOLD:
			update_hold(contact, delta)

		GestureStage.WITHDRAW:
			update_withdraw(
				waypoint,
				base_position,
				delta
			)


# ============================================================
# STAGE - CREAK
# ============================================================

func update_creak(base_position: Vector3) -> void:
	hand_command = base_position
	hand_target.position = base_position

	if stage_elapsed >= creak_duration:
		change_stage(GestureStage.REACH)


# ============================================================
# STAGE - REACH
# ============================================================

func update_reach(
	contact: Vector3,
	waypoint: Vector3,
	delta: float
) -> void:
	var t := get_progress(reach_duration)

	var desired_position := calculate_hand_curve(
		stage_start_position,
		waypoint,
		contact,
		t
	)

	move_hand(desired_position, delta)

	if t >= 1.0 and has_reached(contact):
		change_stage(GestureStage.PUSH)


# ============================================================
# STAGE - PUSH
# ============================================================

func update_push(
	contact: Vector3,
	delta: float
) -> void:
	move_hand(contact, delta)

	if stage_elapsed < push_duration:
		return

	# Intermediate attempts reopen the door.
	if attempts_remaining > 1:
		attempts_remaining -= 1
		change_stage(GestureStage.RETRY)
		return

	# Final attempt: usually hold the door shut.
	if randf() < final_hold_probability:
		change_stage(GestureStage.HOLD)

	else:
		change_stage(GestureStage.WITHDRAW)


# ============================================================
# STAGE - RETRY
# ============================================================

func update_retry(
	contact: Vector3,
	waypoint: Vector3,
	base_position: Vector3,
	delta: float
) -> void:
	var t := get_progress(retry_duration)

	# Begin putting the hand down, then reverse
	# along the same curved path.
	var retreat := (
		sin(t * PI)
		* retry_retreat_amount
	)

	var desired_position := calculate_hand_curve(
		contact,
		waypoint,
		base_position,
		retreat
	)

	move_hand(desired_position, delta)

	if t >= 1.0 and has_reached(contact):
		change_stage(GestureStage.PUSH)


# ============================================================
# STAGE - HOLD CLOSED
# ============================================================

func update_hold(
	contact: Vector3,
	delta: float
) -> void:
	# Keep the hand against the closing door.
	move_hand(contact, delta)

	if stage_elapsed < final_hold_duration:
		return

	var maximum_hold_time := (
		final_hold_duration
		+ final_hold_max_extra
	)

	# Allow a little additional time if the door
	# has not finished closing.
	if (
		door.is_door_closed()
		or stage_elapsed >= maximum_hold_time
	):
		change_stage(GestureStage.WITHDRAW)


# ============================================================
# STAGE - WITHDRAW
# ============================================================

func update_withdraw(
	waypoint: Vector3,
	base_position: Vector3,
	delta: float
) -> void:
	var t := get_progress(withdraw_duration)

	var desired_position := calculate_hand_curve(
		stage_start_position,
		waypoint,
		base_position,
		t
	)

	move_hand(desired_position, delta)

	if t < 1.0:
		return

	if (
		has_reached(base_position)
		or stage_elapsed > withdraw_duration + 0.5
	):
		finish_fumble(base_position)


# ============================================================
# HAND MOVEMENT
# ============================================================

func get_base_hand_position() -> Vector3:
	if secondary_motion is RobotSecondaryMotion:
		var motion := secondary_motion as RobotSecondaryMotion

		if motion.enabled:
			return motion.get_base_hand_position(hand_target)

	elif secondary_motion.get("enabled") == true:
		return hand_target.position

	return original_hand_position


func calculate_hand_curve(
	start: Vector3,
	waypoint: Vector3,
	finish: Vector3,
	t: float
) -> Vector3:
	var progress := smoothstep(
		0.0,
		1.0,
		clampf(t, 0.0, 1.0)
	)

	# Preserve the working trajectory.
	# The waypoint controls lateral curvature,
	# not unnecessary forward/backward movement.
	var control := waypoint

	control.y = lerpf(start.y, finish.y, 0.5)
	control.z = lerpf(start.z, finish.z, 0.5)

	var u := 1.0 - progress

	return (
		start * u * u
		+ control * 2.0 * u * progress
		+ finish * progress * progress
	)


func move_hand(
	desired_position: Vector3,
	delta: float
) -> void:
	var weight := (
		1.0 - exp(-maxf(hand_smoothing, 0.1) * delta)
	)

	hand_command = hand_command.lerp(
		desired_position,
		weight
	)

	hand_target.position = hand_command


func has_reached(position: Vector3) -> bool:
	return (
		hand_command.distance_to(position)
		<= maxf(contact_tolerance, 0.001)
	)


# ============================================================
# DOOR INSPECTION AND HEAD FOCUS
# ============================================================

func update_head_focus() -> void:
	if not is_instance_valid(head_controller):
		return

	var first_attempt := (
		attempts_remaining == attempts_total
	)

	var last_attempt := (
		attempts_remaining == 1
	)

	var should_inspect := (
		(first_attempt and look_down_on_first_attempt)
		or (last_attempt and look_down_on_last_attempt)
	)

	var interacting_with_door := (
		stage == GestureStage.REACH
		or stage == GestureStage.PUSH
		or stage == GestureStage.RETRY
		or stage == GestureStage.HOLD
	)

	if should_inspect and interacting_with_door:
		head_controller.set_focus_target(door_contact)

	else:
		head_controller.clear_focus_target(door_contact)


# ============================================================
# STATE MANAGEMENT
# ============================================================

func change_stage(new_stage: GestureStage) -> void:
	stage = new_stage
	stage_elapsed = 0.0
	stage_start_position = hand_command

	match stage:
		GestureStage.CREAK:
			door.open_door(initial_open_amount)

		GestureStage.PUSH:
			door.close_door()

		GestureStage.RETRY:
			door.open_door(retry_open_amount)

		GestureStage.HOLD:
			door.close_door()

		GestureStage.WITHDRAW:
			door.close_door()

		_:
			pass

	update_head_focus()


func get_progress(duration: float) -> float:
	return clampf(
		stage_elapsed / maxf(duration, 0.001),
		0.0,
		1.0
	)


func prepare_gesture(attempt_count: int) -> void:
	original_hand_position = hand_target.position
	hand_command = original_hand_position

	attempts_total = maxi(attempt_count, 1)
	attempts_remaining = attempts_total


func finish_fumble(base_position: Vector3) -> void:
	hand_target.position = base_position
	hand_command = base_position

	if is_instance_valid(head_controller):
		head_controller.clear_focus_target(door_contact)

	door.resume_automatic()

	stage = GestureStage.IDLE
	stage_elapsed = 0.0

	attempts_remaining = 0
	attempts_total = 0

	schedule_next_gesture()


# ============================================================
# EMOTION AND PROTECTIVENESS
# ============================================================

func get_flight_recovery_threshold() -> float:
	match door_emotion:
		DoorEmotion.ANGRY:
			return angry_recovery_threshold

		DoorEmotion.EXCITED:
			return excited_recovery_threshold

		_:
			return flight_recovery_threshold


func set_door_emotion(emotion: String) -> void:
	match emotion.strip_edges().to_lower():
		"normal":
			door_emotion = DoorEmotion.NORMAL

		"angry":
			door_emotion = DoorEmotion.ANGRY

		"excited":
			door_emotion = DoorEmotion.EXCITED

		_:
			push_warning(
				"RobotDoorGesture: Unknown emotion: " + emotion
			)


# ============================================================
# AUTOMATIC FLIGHT RECOVERY
# ============================================================

func should_recover_door() -> bool:
	if not automatic_flight_recovery:
		return false

	if door.manual_control or door.is_door_latched():
		return false

	return (
		door.opening >= get_flight_recovery_threshold()
	)


func start_flight_recovery() -> void:
	if not references_valid:
		return

	if stage != GestureStage.IDLE:
		return

	prepare_gesture(flight_recovery_attempts)

	# Hold the door near its current opening
	# while the robot reaches for it.
	door.open_door(
		clampf(door.opening, 0.0, 1.0)
	)

	change_stage(GestureStage.REACH)


# ============================================================
# AUTOMATIC TALKING GESTURES
# ============================================================

func update_automatic_gesture(delta: float) -> void:
	# Flight recovery takes priority.
	if should_recover_door():
		start_flight_recovery()
		return

	if not talking or not automatic_fumbling:
		return

	next_gesture_timer -= delta

	if next_gesture_timer > 0.0:
		return

	if door.is_door_latched() and not door.manual_control:
		start_fumble()

	else:
		next_gesture_timer = 1.0


func schedule_next_gesture() -> void:
	var minimum := maxf(minimum_interval, 0.0)
	var maximum := maxf(maximum_interval, minimum)

	next_gesture_timer = randf_range(
		minimum,
		maximum
	)


# ============================================================
# PUBLIC ANIMATION CONTROLS
# ============================================================

func start_fumble() -> void:
	if not references_valid:
		return

	if stage != GestureStage.IDLE:
		return

	var minimum := maxi(minimum_attempts, 1)
	var maximum := maxi(maximum_attempts, minimum)

	prepare_gesture(
		randi_range(minimum, maximum)
	)

	change_stage(GestureStage.CREAK)


func set_talking(value: bool) -> void:
	if talking == value:
		return

	talking = value

	if talking:
		schedule_next_gesture()


func is_fumbling() -> bool:
	return stage != GestureStage.IDLE
