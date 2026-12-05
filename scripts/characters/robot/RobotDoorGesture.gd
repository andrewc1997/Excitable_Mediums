
extends Node

enum GestureStage {
	IDLE,
	CREAK,
	REACH,
	PUSH,
	RETRY,
	WITHDRAW
}

# ==========================================
# REFERENCES
# ==========================================

@export_group("References")

@export var door: RobotDoorPhysics
@export var secondary_motion: Node

@export var hand_target: Marker3D
@export var door_contact: Marker3D
@export var door_approach: Marker3D

# New fixed waypoint.
@export var door_waypoint: Marker3D

# ==========================================
# AUTOMATIC GESTURE
# ==========================================

@export_group("Automatic Gesture")

@export var talking: bool = false
@export var automatic_fumbling: bool = true

@export var minimum_interval: float = 7.0
@export var maximum_interval: float = 15.0

@export_range(1, 5, 1)
var minimum_attempts: int = 1

@export_range(1, 5, 1)
var maximum_attempts: int = 3

# ==========================================
# DOOR MOVEMENT
# ==========================================

@export_group("Door Movement")

@export_range(0.0, 1.0, 0.01)
var initial_open_amount: float = 0.25

@export_range(0.0, 1.0, 0.01)
var retry_open_amount: float = 0.15

# ==========================================
# ANIMATION TIMING
# ==========================================

@export_group("Animation Timing")

@export var creak_duration: float = 1.1
@export var reach_duration: float = 1.0
@export var push_duration: float = 1.0
@export var retry_duration: float = 0.8
@export var withdraw_duration: float = 1.0

# ==========================================
# HAND MOVEMENT
# ==========================================

@export_group("Hand Movement")

@export var hand_smoothing: float = 18.0
@export var contact_tolerance: float = 0.025

@export_range(0.0, 1.0, 0.01)
var retry_retreat_amount: float = 0.45

# ==========================================
# TESTING
# ==========================================

@export_group("Testing")

@export var test_gesture: bool = false

# ==========================================
# INTERNAL STATE
# ==========================================

var stage: GestureStage = GestureStage.IDLE

var stage_elapsed: float = 0.0
var next_gesture_timer: float = 0.0

var attempts_remaining: int = 0

var original_hand_position := Vector3.ZERO

var hand_command := Vector3.ZERO
var stage_start_position := Vector3.ZERO

var hand_parent: Node3D
var references_valid: bool = false


func _ready() -> void:

	process_priority = 50

	if door == null \
		or hand_target == null \
		or door_contact == null \
		or door_approach == null \
		or door_waypoint == null \
		or secondary_motion == null:

		push_error(
			"RobotDoorGesture: Missing references."
		)

		set_process(false)
		return

	hand_parent = hand_target.get_parent() as Node3D

	if hand_parent == null:
		set_process(false)
		return

	original_hand_position = hand_target.position
	hand_command = original_hand_position

	references_valid = true

	schedule_next_gesture()


# ==========================================
# FRAME UPDATE
# ==========================================

func _process(delta: float) -> void:

	if delta <= 0.0:
		return

	if test_gesture:

		test_gesture = false
		start_fumble()

	if stage == GestureStage.IDLE:

		update_automatic_gesture(delta)
		return

	stage_elapsed += delta

	# Read the normal hand position from
	# SecondaryMotion before overriding it.
	var base_position: Vector3 = original_hand_position

	if secondary_motion.get("enabled") == true:
		base_position = hand_target.position

	# Convert all markers into the hand target's
	# local coordinate system.

	var contact: Vector3 = hand_parent.to_local(
		door_contact.global_position
	)

	var approach: Vector3 = hand_parent.to_local(
		door_approach.global_position
	)

	var waypoint: Vector3 = hand_parent.to_local(
		door_waypoint.global_position
	)

	var desired_position: Vector3 = hand_command

	match stage:

		GestureStage.CREAK:

			# Keep the arm moving naturally
			# while the door creaks open.
			hand_command = base_position
			hand_target.position = base_position

			if stage_elapsed >= creak_duration:

				change_stage(GestureStage.REACH)

			return

		GestureStage.REACH:

			var t: float = get_progress(
				reach_duration
			)

			desired_position = calculate_reach(
				stage_start_position,
				waypoint,
				approach,
				contact,
				t
			)

			move_hand(desired_position, delta)

			# Do not close the door until the
			# hand target has reached contact.
			if t >= 1.0 and \
				hand_command.distance_to(contact) \
				<= contact_tolerance:

				change_stage(GestureStage.PUSH)

		GestureStage.PUSH:

			# Follow the door while it closes.
			move_hand(contact, delta)

			if stage_elapsed >= push_duration:

				attempts_remaining -= 1

				if attempts_remaining > 0:

					change_stage(
						GestureStage.RETRY
					)

				else:

					change_stage(
						GestureStage.WITHDRAW
					)

		GestureStage.RETRY:

			var t: float = get_progress(
				retry_duration
			)

			# Only pull the hand back slightly.
			# No large backwards movement.
			var retreat: float = (
				sin(t * PI)
				* retry_retreat_amount
			)

			desired_position = contact.lerp(
				approach,
				retreat
			)

			move_hand(desired_position, delta)

			if t >= 1.0 and \
				hand_command.distance_to(contact) \
				<= contact_tolerance:

				change_stage(GestureStage.PUSH)

		GestureStage.WITHDRAW:

			var t: float = get_progress(
				withdraw_duration
			)

			desired_position = calculate_withdraw(
				stage_start_position,
				approach,
				waypoint,
				base_position,
				t
			)

			move_hand(desired_position, delta)

			if t >= 1.0:

				if hand_command.distance_to(
					base_position
				) <= contact_tolerance:

					finish_fumble(base_position)

				elif stage_elapsed > \
					withdraw_duration + 0.5:

					finish_fumble(base_position)


# ==========================================
# REACHING PATH
# ==========================================

func calculate_reach(
	start: Vector3,
	waypoint: Vector3,
	approach: Vector3,
	contact: Vector3,
	t: float
) -> Vector3:

	# First move around the outside of the body.
	if t < 0.40:

		return start.lerp(
			waypoint,
			smoothstep(0.0, 1.0, t / 0.40)
		)

	# Then move across the front of the body.
	elif t < 0.75:

		return waypoint.lerp(
			approach,
			smoothstep(
				0.0,
				1.0,
				(t - 0.40) / 0.35
			)
		)

	# Finally bring the claw onto the door.
	return approach.lerp(
		contact,
		smoothstep(
			0.0,
			1.0,
			(t - 0.75) / 0.25
		)
	)


# ==========================================
# WITHDRAWAL PATH
# ==========================================

func calculate_withdraw(
	start: Vector3,
	approach: Vector3,
	waypoint: Vector3,
	home: Vector3,
	t: float
) -> Vector3:

	# Pull away from the door first.
	if t < 0.25:

		return start.lerp(
			approach,
			smoothstep(0.0, 1.0, t / 0.25)
		)

	# Move around the outside of the body.
	elif t < 0.60:

		return approach.lerp(
			waypoint,
			smoothstep(
				0.0,
				1.0,
				(t - 0.25) / 0.35
			)
		)

	# Return to normal idle movement.
	return waypoint.lerp(
		home,
		smoothstep(
			0.0,
			1.0,
			(t - 0.60) / 0.40
		)
	)


# ==========================================
# SMOOTH HAND MOVEMENT
# ==========================================

func move_hand(
	desired_position: Vector3,
	delta: float
) -> void:

	# Maintain a separate position so that
	# SecondaryMotion cannot cause snapping
	# between the idle and gesture positions.

	hand_command = hand_command.lerp(
		desired_position,
		1.0 - exp(
			-maxf(hand_smoothing, 0.1) * delta
		)
	)

	hand_target.position = hand_command


# ==========================================
# GESTURE STATE CONTROL
# ==========================================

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

		GestureStage.WITHDRAW:

			door.close_door()

		_:
			pass


func get_progress(duration: float) -> float:

	return clampf(
		stage_elapsed / maxf(duration, 0.001),
		0.0,
		1.0
	)


# ==========================================
# AUTOMATIC GESTURES
# ==========================================

func update_automatic_gesture(delta: float) -> void:

	if not talking or not automatic_fumbling:
		return

	next_gesture_timer -= delta

	if next_gesture_timer > 0.0:
		return

	if door.is_door_latched() \
		and not door.manual_control:

		start_fumble()

	else:

		next_gesture_timer = 1.0


func schedule_next_gesture() -> void:

	next_gesture_timer = randf_range(
		minimum_interval,
		maxf(
			maximum_interval,
			minimum_interval
		)
	)


# ==========================================
# PUBLIC ANIMATION CONTROLS
# ==========================================

func start_fumble() -> void:

	if not references_valid:
		return

	if stage != GestureStage.IDLE:
		return

	original_hand_position = hand_target.position
	hand_command = original_hand_position

	attempts_remaining = randi_range(
		maxi(minimum_attempts, 1),
		maxi(minimum_attempts, maximum_attempts)
	)

	change_stage(GestureStage.CREAK)


func finish_fumble(base_position: Vector3) -> void:

	hand_target.position = base_position
	hand_command = base_position

	door.resume_automatic()

	stage = GestureStage.IDLE
	stage_elapsed = 0.0

	schedule_next_gesture()


func set_talking(value: bool) -> void:

	talking = value

	if value:

		schedule_next_gesture()


func is_fumbling() -> bool:

	return stage != GestureStage.IDLE
