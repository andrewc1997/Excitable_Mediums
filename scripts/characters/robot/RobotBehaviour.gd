class_name RobotBehaviour
extends Node

signal emotion_changed(new_emotion: int)

# ============================================================
# EMOTIONS
# ============================================================

enum Emotion {
	NORMAL,
	ANGRY,
	EXCITED
}

# ============================================================
# REFERENCES
# ============================================================

@export_group("References")

@export var flight: RobotHover
@export var head: RobotHeadInertia
@export var secondary_motion: RobotSecondaryMotion

@export var display: RobotDisplayController
@export var door_gesture: RobotDoorGesture

# ============================================================
# EMOTIONAL STATE
# ============================================================

@export_group("Emotion")

@export var emotion: Emotion = Emotion.NORMAL

@export_range(0.1, 20.0, 0.1)
var transition_speed: float = 4.0

# ============================================================
# DEBUG
# ============================================================

@export_group("Debug")

@export var enable_test_controls: bool = false
@export var print_emotion_changes: bool = true

# ============================================================
# INTERNAL STATE
# ============================================================

var applied_emotion: int = -1

var excited_weight: float = 0.0
var angry_weight: float = 0.0

var normal_expression: RobotFaceCanvas.FaceExpression = (
	RobotFaceCanvas.FaceExpression.NEUTRAL
)


# ============================================================
# INITIALISATION
# ============================================================

func _ready() -> void:
	process_priority = -10

	set_process(false)
	set_process_input(false)

	# Initialise after the other robot nodes are ready.
	call_deferred("initialise_behaviour")


func initialise_behaviour() -> void:
	find_robot_controllers()
	validate_references()

	# Preserve the original configured face.
	if display != null and display.face_display != null:
		normal_expression = display.face_display.expression

	apply_emotion()

	set_process(true)
	set_process_input(true)
func validate_references() -> void:
	if flight == null:
		push_warning("RobotBehaviour: Flight not assigned.")

	if head == null:
		push_warning("RobotBehaviour: Head not assigned.")

	if secondary_motion == null:
		push_warning("RobotBehaviour: SecondaryMotion not assigned.")

	if display == null:
		push_warning("RobotBehaviour: Display not assigned.")

	if door_gesture == null:
		push_warning("RobotBehaviour: DoorGesture not assigned.")


func find_robot_controllers() -> void:
	# Automatically find HoverMotion if not assigned.
	if flight == null:
		flight = get_parent().get_node_or_null(
			"HoverMotion"
		) as RobotHover

	if flight == null:
		push_error("RobotBehaviour: HoverMotion not found.")
		return

	# Search all descendants, including children
	# belonging to the instantiated Robot scene.
	for child in flight.find_children("*", "", true, false):

		if head == null and child is RobotHeadInertia:
			head = child as RobotHeadInertia

		if secondary_motion == null and child is RobotSecondaryMotion:
			secondary_motion = child as RobotSecondaryMotion

		if display == null and child is RobotDisplayController:
			display = child as RobotDisplayController

		if door_gesture == null and child is RobotDoorGesture:
			door_gesture = child as RobotDoorGesture

	# Print connection results.
	print("")
	print("===== ROBOT BEHAVIOUR REFERENCES =====")

	print("Flight: ", "Connected" if flight != null else "Missing")
	print("Head: ", "Connected" if head != null else "Missing")
	print("Secondary Motion: ", "Connected" if secondary_motion != null else "Missing")
	print("Display: ", "Connected" if display != null else "Missing")
	print("Door Gesture: ", "Connected" if door_gesture != null else "Missing")

	print("======================================")


# ============================================================
# MAIN UPDATE
# ============================================================

func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	# Supports changing the emotion directly
	# through the Remote Inspector.
	if applied_emotion != emotion:
		apply_emotion()

	update_emotion_blending(delta)
	update_movement_controllers()


# ============================================================
# APPLY EMOTION
# ============================================================

func apply_emotion() -> void:
	applied_emotion = emotion

	match emotion:
		Emotion.NORMAL:
			apply_normal()

		Emotion.ANGRY:
			apply_angry()

		Emotion.EXCITED:
			apply_excited()

	if print_emotion_changes:
		print(
			"RobotBehaviour: Emotion changed to ",
			get_emotion_name()
		)

	emotion_changed.emit(emotion)


func apply_normal() -> void:
	if display != null:
		display.set_expression(normal_expression)

	if door_gesture != null:
		door_gesture.set_door_emotion("normal")


func apply_angry() -> void:
	if display != null:
		display.set_expression(
			RobotFaceCanvas.FaceExpression.ANGRY
		)

	if door_gesture != null:
		door_gesture.set_door_emotion("angry")


func apply_excited() -> void:
	if display != null:
		display.set_expression(
			RobotFaceCanvas.FaceExpression.EXCITED
		)

	if door_gesture != null:
		door_gesture.set_door_emotion("excited")


# ============================================================
# SMOOTH EMOTION TRANSITIONS
# ============================================================

func update_emotion_blending(delta: float) -> void:
	var target_excited: float = 0.0
	var target_angry: float = 0.0

	match emotion:
		Emotion.EXCITED:
			target_excited = 1.0

		Emotion.ANGRY:
			target_angry = 1.0

	var weight := (
		1.0 - exp(-maxf(transition_speed, 0.1) * delta)
	)

	excited_weight = lerpf(
		excited_weight,
		target_excited,
		weight
	)

	angry_weight = lerpf(
		angry_weight,
		target_angry,
		weight
	)

	if absf(excited_weight - target_excited) < 0.001:
		excited_weight = target_excited

	if absf(angry_weight - target_angry) < 0.001:
		angry_weight = target_angry


func update_movement_controllers() -> void:
	if flight != null:
		flight.set_emotion_weights(
			excited_weight,
			angry_weight
		)

	if head != null:
		head.set_emotion_weights(
			excited_weight,
			angry_weight
		)

	if secondary_motion != null:
		secondary_motion.set_emotion_weights(
			excited_weight,
			angry_weight
		)


# ============================================================
# PUBLIC EMOTION CONTROLS
# ============================================================

func set_emotion(value: String) -> void:
	match value.strip_edges().to_lower():
		"normal":
			emotion = Emotion.NORMAL

		"angry":
			emotion = Emotion.ANGRY

		"excited":
			emotion = Emotion.EXCITED

		_:
			push_warning(
				"RobotBehaviour: Unknown emotion: " + value
			)
			return

	if is_node_ready() and applied_emotion != emotion:
		apply_emotion()


func get_emotion_name() -> String:
	match emotion:
		Emotion.ANGRY:
			return "Angry"

		Emotion.EXCITED:
			return "Excited"

		_:
			return "Normal"


func is_angry() -> bool:
	return emotion == Emotion.ANGRY


func is_excited() -> bool:
	return emotion == Emotion.EXCITED


# ============================================================
# PUBLIC CHARACTER CONTROLS
# ============================================================

func set_talking(value: bool) -> void:
	if door_gesture != null:
		door_gesture.set_talking(value)


func set_idle_roaming(value: bool) -> void:
	if flight != null:
		flight.set_idle_roaming(value)


func look_at_target(target: Node3D) -> void:
	if head != null:
		head.set_focus_target(target)


func resume_mouse_tracking() -> void:
	if head != null:
		head.clear_focus_target()


func fumble_door() -> void:
	if door_gesture != null:
		door_gesture.start_fumble()


# ============================================================
# KEYBOARD TESTING
# ============================================================

func _input(event: InputEvent) -> void:
	if not enable_test_controls:
		return

	if event is InputEventKey:
		if not event.pressed or event.echo:
			return

		match event.keycode:
			KEY_9:
				set_emotion("normal")

			KEY_0:
				set_emotion("excited")

			KEY_MINUS:
				set_emotion("angry")
