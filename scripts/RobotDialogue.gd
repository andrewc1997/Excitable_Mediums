extends CanvasLayer

# ============================================================
# SIGNALS
# ============================================================


# ============================================================
# STORY CONTROL
# ============================================================

@export var offscreen_height: float = -0.50
@export var enable_test_controls: bool = true

var _interlude_active: bool = false
var _story_skip_requested: bool = false
var _story_generation: int = 0
var _skip_hint: Label
var _story_aborted: bool = false
# Temporary overrides, not new IK solvers. Applied after secondary motion
# and door gestures (20/50), before the working envelopes (60).
var _arm_poses: Dictionary = {}
var _wrist_spins: Dictionary = {}
var _door_settings: Dictionary = {}
# Editor-only held poses. Never active during campaign playback.
var _live_preview_active: bool = false
var _live_flight_key: Array = []
var _live_emotion: String = ""

# Script-owned gaze. The existing head controller still performs the IK,
# rotation smoothing and collision protection.
var _gaze_head: Node3D
var _gaze_marker: Marker3D
var _gaze_camera: Camera3D
var _gaze_saved_mouse: Dictionary = {}
var _gaze_focus_property: String = ""
var _gaze_tracking_distance: float = 0.35
var _gaze_angles: Vector2 = Vector2.ZERO
var _gaze_velocity: Vector2 = Vector2.ZERO
var _gaze_goal: Vector2 = Vector2.ZERO
var _gaze_from: Vector2 = Vector2.ZERO
var _gaze_elapsed: float = 0.0
var _gaze_duration: float = 0.0
var _gaze_response: float = 0.35
var _gaze_live: bool = false
var _gaze_moving: bool = false
# A gesture adds a temporary offset to the currently held gaze.
# Separate model yaw; the flight controller retains ownership of HoverMotion.
var _body_root: Node3D
var _body_rest_basis: Basis = Basis.IDENTITY
var _body_yaw: float = 0.0
var _body_goal: float = 0.0
var _body_velocity: float = 0.0
var _body_from: float = 0.0
var _body_elapsed: float = 0.0
var _body_duration: float = 1.0
var _body_response: float = 0.35
var _body_live: bool = false
var _body_moving: bool = false
var _body_releasing: bool = false

var _gesture_active: bool = false
var _gesture_name: String = "nod_yes"
var _gesture_base: Vector2 = Vector2.ZERO
var _gesture_strength: float = 12.0
var _gesture_cycle: float = 1.6
var _gesture_repetitions: int = 1
var _gesture_elapsed: float = 0.0

signal emotion_requested(emotion: String)
signal line_started(line_id: String, event_name: String)
signal line_finished(line_id: String)
signal line_interrupted(line_id: String)

# ============================================================
# SETTINGS
# ============================================================

const DATA_PATH := "res://dialogue/robot_lines.json"
const STORY_PATH := "res://dialogue/robot_story.json"

const MAX_QUEUE := 3
const CHARACTERS_PER_SECOND := 38.0
const FADE_SECONDS := 0.30


# ============================================================
# STATE
# ============================================================

enum State {
	IDLE,
	TYPING,
	HOLDING,
	FADING
}

var personality: String = "normal"

var robot: RobotBehaviour
var scene_id: int = -1

var _lines: Array[Dictionary] = []
var _queue: Array[Dictionary] = []

var _queued_ids: Dictionary = {}
var _shown_once: Dictionary = {}
var _last_shown: Dictionary = {}

var _current: Dictionary = {}

var _state: State = State.IDLE

var _elapsed: float = 0.0

var _label: Label

# ============================================================
# INITIALISATION
# ============================================================

func _ready() -> void:
	layer = 100
	process_priority = 55

	_create_ui()
	set_interlude_layout(false)
	_load_lines()


# ============================================================
# ROBOT CONNECTION
# ============================================================

func _sync_scene() -> void:
	var scene := get_tree().current_scene

	var new_id: int = -1

	if is_instance_valid(scene):
		new_id = scene.get_instance_id()

	if new_id == scene_id:
		return

	# Invalidate any coroutine from the old scene.
	clear_live_preview()
	_clear_story_motion()
	_release_body_turn(true)
	_story_generation += 1
	_interlude_active = false
	_story_skip_requested = false
	_story_aborted = false
	clear_dialogue()
	set_interlude_layout(false)

	robot = null
	scene_id = new_id


	if not is_instance_valid(scene):
		return

	var robot_layer := scene.get_node_or_null("RobotLayer")

	if robot_layer == null:
		return

	# Search instantiated scene children.
	for child in robot_layer.find_children("*", "", true, false):
		if child is RobotBehaviour:
			robot = child as RobotBehaviour
			break

	if is_instance_valid(robot):
		print("RobotDialogue: Connected to RobotBehaviour.")

		if personality in ["normal", "angry", "excited"]:
			robot.set_emotion(personality)
	else:
		push_warning(
			"RobotDialogue: RobotBehaviour not found."
		)


func _set_robot_talking(value: bool) -> void:
	if is_instance_valid(robot):
		robot.set_talking(value)


# ============================================================
# MAIN UPDATE
# ============================================================

func _process(delta: float) -> void:
	_sync_scene()
	_update_body_turn(delta)
	_update_story_arm_poses(delta)
	_update_story_gaze(delta)

	if not is_instance_valid(robot):
		return

	if _state == State.IDLE:
		return

	_elapsed += delta

	match _state:
		State.TYPING:
			update_typing()

		State.HOLDING:
			update_holding()

		State.FADING:
			update_fading()



# ============================================================
# TYPEWRITER EFFECT
# ============================================================

func update_typing() -> void:
	var speed: float = float(
		_current.get(
			"characters_per_second",
			CHARACTERS_PER_SECOND
		)
	)

	speed = maxf(speed, 1.0)

	_label.visible_characters = mini(
		_label.text.length(),
		int(_elapsed * speed)
	)

	if _label.visible_characters >= _label.text.length():
		_state = State.HOLDING
		_elapsed = 0.0

		_set_robot_talking(false)


func update_holding() -> void:
	# Story dialogue waits for the player unless automatic advance is requested.
	if (
		_interlude_active
		and bool(_current.get("allow_skip", true))
		and not bool(_current.get("auto_advance", false))
	):
		return

	var default_hold := clampf(
		float(_label.text.length()) / 18.0,
		2.0,
		5.0
	)

	var hold_time: float = float(
		_current.get("hold_seconds", default_hold)
	)

	if _elapsed >= maxf(hold_time, 0.0):
		_state = State.FADING
		_elapsed = 0.0


func update_fading() -> void:
	_label.modulate.a = maxf(
		0.0,
		1.0 - _elapsed / FADE_SECONDS
	)

	if _elapsed >= FADE_SECONDS:
		_finish_line()


# ============================================================
# PUBLIC DIALOGUE CONTROLS
# ============================================================

func trigger(event_name: String) -> bool:
	_sync_scene()

	# Scripted performances own the dialogue display exclusively.
	if _interlude_active:
		return false

	if not is_instance_valid(robot):
		return false

	var options: Array[Dictionary] = []

	for line in _lines:
		if str(line.get("event", "")) != event_name:
			continue

		if _can_play(line):
			options.append(line)

	if options.is_empty():
		return false

	var selected: Dictionary = options.pick_random()

	return _schedule(selected)


func say(line_id: String, force: bool = false) -> bool:
	_sync_scene()

	# Scripted performances own the dialogue display exclusively.
	if _interlude_active:
		return false

	if not is_instance_valid(robot):
		return false

	for line in _lines:
		if str(line.get("id", "")) == line_id:

			if force or _can_play(line):
				return _schedule(line)

			return false

	push_warning(
		"RobotDialogue: Unknown line ID: " + line_id
	)

	return false


func set_personality(new_personality: String) -> void:
	new_personality = new_personality.strip_edges().to_lower()

	if new_personality == personality:
		return

	personality = new_personality

	clear_dialogue()
	_sync_scene()

	if is_instance_valid(robot):
		if personality in ["normal", "angry", "excited"]:
			robot.set_emotion(personality)

	trigger("personality_changed")


func clear_dialogue() -> void:
	_set_robot_talking(false)

	_queue.clear()
	_queued_ids.clear()

	_current = {}

	_state = State.IDLE
	_elapsed = 0.0

	if is_instance_valid(_label):
		_label.visible = false
		_label.text = ""


func skip_line() -> void:
	if _state == State.IDLE:
		return

	if not bool(_current.get("allow_skip", true)):
		return

	if _state == State.TYPING:
		_label.visible_characters = -1

		_state = State.HOLDING
		_elapsed = 0.0

		_set_robot_talking(false)
	else:
		_finish_line()


# ============================================================
# LINE ELIGIBILITY
# ============================================================

func _can_play(line: Dictionary) -> bool:
	var id := str(line.get("id", ""))

	if id.is_empty():
		return false

	if id == current_line_id():
		return false

	if _queued_ids.has(id):
		return false

	var required_personality := str(
		line.get("personality", "any")
	)

	if (
		required_personality != "any"
		and required_personality != personality
	):
		return false

	if bool(line.get("once", false)):
		if _shown_once.has(id):
			return false

	var now := float(Time.get_ticks_msec()) / 1000.0

	var cooldown: float = float(
		line.get("cooldown", 0.0)
	)

	var last_played: float = float(
		_last_shown.get(id, -1000000.0)
	)

	return now - last_played >= cooldown


# ============================================================
# QUEUE AND PRIORITIES
# ============================================================

func _schedule(line: Dictionary) -> bool:
	var id := str(line.get("id", ""))

	if id == current_line_id() or _queued_ids.has(id):
		return false

	if _state == State.IDLE:
		_start_line(line)
		return true

	var new_priority: int = int(
		line.get("priority", 0)
	)

	var current_priority: int = int(
		_current.get("priority", 0)
	)

	# More important dialogue can interrupt.
	if new_priority > current_priority:
		var old_id := current_line_id()

		_set_robot_talking(false)
		line_interrupted.emit(old_id)

		_start_line(line)
		return true

	if _queue.size() >= MAX_QUEUE:
		return false

	_queue.append(line)
	_queued_ids[id] = true

	return true


func _play_next_queued_line() -> void:
	if _queue.is_empty():
		return

	# Select the highest-priority waiting line.
	var best_index: int = 0

	for i in range(1, _queue.size()):
		var candidate: int = int(
			_queue[i].get("priority", 0)
		)

		var current_best: int = int(
			_queue[best_index].get("priority", 0)
		)

		if candidate > current_best:
			best_index = i

	var next_line: Dictionary = _queue[best_index]

	_queue.remove_at(best_index)

	_queued_ids.erase(
		str(next_line.get("id", ""))
	)

	_start_line(next_line)


# ============================================================
# LINE PLAYBACK
# ============================================================

func _start_line(line: Dictionary) -> void:
	_current = line

	_label.text = str(line.get("text", ""))
	_label.visible_characters = 0

	_label.visible = true
	_label.modulate.a = 1.0

	_elapsed = 0.0
	_state = State.TYPING

	var id := current_line_id()

	_last_shown[id] = (
		float(Time.get_ticks_msec()) / 1000.0
	)

	if bool(line.get("once", false)):
		_shown_once[id] = true

	apply_line_behaviour(line)

	line_started.emit(
		id,
		str(line.get("event", ""))
	)


func _finish_line() -> void:
	var old_id := current_line_id()

	_set_robot_talking(false)

	_label.visible = false
	_label.text = ""

	_current = {}

	_state = State.IDLE
	_elapsed = 0.0

	line_finished.emit(old_id)

	if _state == State.IDLE:
		_play_next_queued_line()


# ============================================================
# ROBOT BEHAVIOUR
# ============================================================

func apply_line_behaviour(line: Dictionary) -> void:
	if not is_instance_valid(robot):
		return

	# If no emotion is specified, preserve the
	# robot's current emotional state.
	var requested_emotion := str(
		line.get("emotion", "keep")
	).to_lower()

	if requested_emotion == "neutral":
		requested_emotion = "normal"

	if requested_emotion in ["normal", "angry", "excited"]:
		robot.set_emotion(requested_emotion)
		emotion_requested.emit(requested_emotion)

	# Allow procedural talking-related behaviour.
	_set_robot_talking(
		bool(line.get("talking", true))
	)

	# Optional robot flight command.
	var movement: Variant = line.get("move_to", null)

	if movement is Dictionary and robot.flight != null:
		var screen_position := Vector2(
			float(movement.get("x", 0.84)),
			float(movement.get("y", 0.76))
		)

		var depth: float = float(
			movement.get("depth", 9.0)
		)

		robot.flight.fly_to(screen_position, depth)


# ============================================================
# INPUT AND TEST CONTROLS
# ============================================================

func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	if not event.pressed or event.echo:
		return

	if _interlude_active:
		if event.keycode in [KEY_SPACE, KEY_ENTER]:
			skip_line()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE:
			skip_story()
			get_viewport().set_input_as_handled()
		return

	if not enable_test_controls or not OS.is_debug_build():
		return

	match event.keycode:
		KEY_F9:
			say("test_intro", true)
		KEY_F10:
			trigger("puzzle_failed")
		KEY_F11:
			trigger("puzzle_completed")
		KEY_F12:
			skip_line()


# ============================================================
# JSON LOADING
# ============================================================

func _load_lines() -> void:
	_lines.clear()

	if not FileAccess.file_exists(DATA_PATH):
		push_error(
			"RobotDialogue: Missing " + DATA_PATH
		)
		return

	var parser := JSON.new()

	var result := parser.parse(
		FileAccess.get_file_as_string(DATA_PATH)
	)

	if result != OK:
		push_error(
			"RobotDialogue: JSON error on line "
			+ str(parser.get_error_line())
			+ ": "
			+ parser.get_error_message()
		)
		return

	var parsed: Variant = parser.data

	if not parsed is Array:
		push_error(
			"RobotDialogue: JSON must contain an array."
		)
		return

	var loaded_ids: Dictionary = {}

	for item in parsed:
		if not item is Dictionary:
			continue

		if not (
			item.has("id")
			and item.has("text")
			and item.has("event")
		):
			push_warning(
				"RobotDialogue: Invalid dialogue entry."
			)
			continue

		var id := str(item.get("id", ""))

		if id.is_empty() or loaded_ids.has(id):
			push_warning(
				"RobotDialogue: Invalid or duplicate ID: " + id
			)
			continue

		loaded_ids[id] = true
		_lines.append(item)

	print(
		"RobotDialogue: Loaded ",
		_lines.size(),
		" dialogue lines."
	)


# ============================================================
# USER INTERFACE
# ============================================================

func _create_ui() -> void:
	var screen := Control.new()

	screen.name = "DialogueScreen"
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE

	add_child(screen)

	screen.set_anchors_and_offsets_preset(
		Control.PRESET_FULL_RECT
	)

	_label = Label.new()
	_label.name = "DialogueText"

	screen.add_child(_label)

	# Relative screen position.
	_label.anchor_left = 0.06
	_label.anchor_right = 0.74
	_label.anchor_top = 0.06
	_label.anchor_bottom = 0.25

	_label.offset_left = 0.0
	_label.offset_right = 0.0
	_label.offset_top = 0.0
	_label.offset_bottom = 0.0

	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP

	# Soft blue text to complement the game background.
	_label.add_theme_color_override(
		"font_color",
		Color(0.20, 0.34, 0.46)
	)

	_label.add_theme_font_size_override(
		"font_size",
		24
	)

	_label.add_theme_constant_override(
		"line_spacing",
		6
	)

	_label.visible = false


# ============================================================
# PUBLIC INFORMATION
# ============================================================

func line_count() -> int:
	return _lines.size()


func has_event(event_name: String) -> bool:
	for line in _lines:
		if str(line.get("event", "")) == event_name:
			return true

	return false


func current_line_id() -> String:
	return str(_current.get("id", ""))


func current_text() -> String:
	if is_instance_valid(_label):
		return _label.text

	return ""


func is_speaking() -> bool:
	return _state == State.TYPING


func is_dialogue_active() -> bool:
	return _state != State.IDLE


# ============================================================
# PUZZLE LIFECYCLE - NO AUTOMATIC CHECK-INS
# ============================================================

func puzzle_started() -> void:
	_sync_scene()
	_clear_story_motion()
	clear_dialogue()
	set_interlude_layout(false)
	fly_above_screen()


func puzzle_ended() -> void:
	_clear_story_motion()
	clear_dialogue()


func fly_above_screen() -> void:
	if not is_instance_valid(robot) or not is_instance_valid(robot.flight):
		return
	var flight := robot.flight
	flight.set_idle_roaming(false)
	flight.fly_to(Vector2(flight.current_screen_position.x, offscreen_height), flight.current_depth)


# Explicit manual command only; never called by an observation timer.
func return_to_player() -> void:
	if not is_instance_valid(robot) or not is_instance_valid(robot.flight):
		return
	robot.flight.fly_to(Vector2(0.5, 0.5), 9.0)


# ============================================================
# STORY SEQUENCES
# ============================================================

# PlayerMode calls this while the old puzzle is invisible.
func play_interlude_for(next_level: String) -> void:
	await play_story("before_" + next_level.get_file().get_basename())


# Other callers may await a named sequence when gameplay is locked.
func play_story(event_name: String) -> void:
	await play_story_commands(event_name, load_story_sequence(event_name))


# Shared by campaign playback and the in-game story sequencer.
# The editor can pass an unsaved sequence without writing to disk.
func play_story_commands(event_name: String, commands: Array) -> void:
	_sync_scene()
	if _interlude_active or not is_instance_valid(robot):
		return
	if commands.is_empty():
		return
	commands = commands.duplicate(true)
	var error: String = validate_story_commands(commands)
	if not error.is_empty():
		push_warning("RobotStory: " + error)
		return

	clear_live_preview()
	_clear_story_motion()
	clear_dialogue()
	_interlude_active = true
	_story_skip_requested = false
	_story_aborted = false
	_story_generation += 1
	var generation: int = _story_generation
	var original_scene_id: int = scene_id

	# Scripted position is authoritative; normal hover still runs.
	if is_instance_valid(robot.flight):
		robot.flight.set_idle_roaming(false)
	# Lock gaze for the entire performance, not just individual Look steps.
	if not _acquire_story_gaze():
		push_warning("RobotStory: Head focus controller not found; scripted gaze unavailable.")
	set_interlude_layout(true, false)
	print("RobotStory: Playing ", event_name)

	var first: int = 0
	while first < commands.size() and story_is_active(original_scene_id, generation):
		var end: int = first + 1
		while end < commands.size() and bool(commands[end].get("with_previous", false)):
			end += 1
		var completed: bool = await _execute_group(commands, first, end, event_name, original_scene_id, generation)
		if not completed:
			break
		first = end

	# Do not let a coroutine from an old scene reset a new performance.
	if generation != _story_generation or scene_id != original_scene_id:
		return
	_clear_story_motion()
	clear_dialogue()
	if _story_skip_requested:
		fly_above_screen()
		print("RobotStory: Skipped ", event_name)
	elif _story_aborted:
		push_warning("RobotStory: Aborted " + event_name)
	else:
		print("RobotStory: Ended ", event_name)
	_interlude_active = false
	_story_skip_requested = false
	_story_aborted = false
	set_interlude_layout(false)


func execute_story_command(step: Dictionary, event_name: String, index: int, original_scene_id: int, generation: int) -> bool:
	var command: String = str(step.get("command", "")).to_lower()
	match command:
		"move":
			if not is_instance_valid(robot.flight):
				return false
			var flight := robot.flight
			var destination := Vector2(
				float(step.get("x", flight.current_screen_position.x)),
				float(step.get("y", flight.current_screen_position.y))
			)
			var depth: float = float(step.get("depth", flight.current_depth))
			flight.fly_to(destination, depth)
			if bool(step.get("wait", true)):
				return await story_wait_for_flight(original_scene_id, generation, float(step.get("timeout", 10.0)))

		"emotion":
			var requested: String = str(step.get("value", "normal")).to_lower()
			if requested in ["normal", "angry", "excited"]:
				robot.set_emotion(requested)
				emotion_requested.emit(requested)
			else:
				push_warning("RobotStory: Unknown emotion: " + requested)

		"wait":
			return await story_wait(float(step.get("seconds", 1.0)), original_scene_id, generation)

		"say":
			return await story_play_text(step, event_name, index, false, original_scene_id, generation)

		"text":
			var departed: bool = await story_leave_screen(original_scene_id, generation, true)
			if not departed:
				return false
			return await story_play_text(step, event_name, index, true, original_scene_id, generation)

		"leave":
			return await story_leave_screen(original_scene_id, generation, bool(step.get("wait", true)))

		"point", "arm":
			return await _story_arm_pose(step, original_scene_id, generation)

		"spin":
			return await _story_spin(step, original_scene_id, generation)

		"body_turn":
			return await _story_body_turn(step, original_scene_id, generation)

		"look":
			return await _story_look(step, original_scene_id, generation)

		"gesture":
			return await _story_gesture(step, original_scene_id, generation)

		"action":
			return await story_perform_action(step, original_scene_id, generation)

		_:
			push_warning("RobotStory: Unknown command: " + command)
			return false

	return story_is_active(original_scene_id, generation)


func story_play_text(step: Dictionary, event_name: String, index: int, text_only: bool, original_scene_id: int, generation: int) -> bool:
	if not story_is_active(original_scene_id, generation):
		return false

	# Optional line_id reuses a line from robot_lines.json without random selection.
	var line: Dictionary = {}
	if step.has("line_id"):
		var requested_id: String = str(step["line_id"])
		for entry in _lines:
			if str(entry.get("id", "")) == requested_id:
				line = entry.duplicate(true)
				break
		if line.is_empty():
			push_warning("RobotStory: Unknown line_id: " + requested_id)
			return false
	line.merge(step, true)
	line["id"] = event_name + "_" + str(index)
	line["event"] = event_name
	# Story lines are explicit. Do not start a random talking-door gesture
	# unless the author opts into it for this command.
	line["talking"] = not text_only and bool(step.get("talking", false))
	line.erase("move_to")
	if text_only:
		line["emotion"] = "keep"
	set_interlude_layout(true, text_only)
	_start_line(line)
	while story_is_active(original_scene_id, generation) and is_dialogue_active():
		await get_tree().process_frame
	return story_is_active(original_scene_id, generation)


func story_leave_screen(original_scene_id: int, generation: int, wait_for_arrival: bool) -> bool:
	if not story_is_active(original_scene_id, generation):
		return false
	if not is_instance_valid(robot.flight):
		return false
	fly_above_screen()
	if not wait_for_arrival:
		return story_is_active(original_scene_id, generation)
	var arrived: bool = await story_wait_for_flight(original_scene_id, generation, 10.0)
	if not arrived or not is_instance_valid(robot.flight):
		return false
	if robot.flight.current_screen_position.y > offscreen_height + 0.02:
		push_warning("RobotStory: Robot did not reach the off-screen destination.")
		return false
	return true


func story_wait_for_flight(original_scene_id: int, generation: int, timeout: float) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(maxf(timeout, 0.1) * 1000.0)
	while story_is_active(original_scene_id, generation):
		if not is_instance_valid(robot.flight):
			return false
		if not robot.flight.is_flying:
			return true
		if Time.get_ticks_msec() >= deadline:
			push_warning("RobotStory: Flight timed out.")
			return false
		await get_tree().process_frame
	return false


func story_perform_action(step: Dictionary, original_scene_id: int, generation: int) -> bool:
	var action_name: String = str(step.get("name", "")).to_lower()
	match action_name:
		"blink":
			if is_instance_valid(robot.display):
				robot.display.blink()

		"fumble_door":
			if not is_instance_valid(robot.door_gesture):
				push_warning("RobotStory: Door gesture controller missing.")
				return false
			robot.fumble_door()
			if bool(step.get("wait", true)):
				var deadline: int = Time.get_ticks_msec() + int(maxf(float(step.get("timeout", 20.0)), 0.1) * 1000.0)
				while story_is_active(original_scene_id, generation):
					if not is_instance_valid(robot.door_gesture):
						return false
					if not robot.door_gesture.is_fumbling():
						break
					if Time.get_ticks_msec() >= deadline:
						push_warning("RobotStory: Door gesture timed out.")
						return false
					await get_tree().process_frame

		_:
			push_warning("RobotStory: Unknown action: " + action_name)
			return false
	return story_is_active(original_scene_id, generation)


func story_wait(seconds: float, original_scene_id: int, generation: int) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(maxf(seconds, 0.0) * 1000.0)
	while story_is_active(original_scene_id, generation) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	return story_is_active(original_scene_id, generation)


func story_is_active(original_scene_id: int, generation: int) -> bool:
	if not is_inside_tree() or not _interlude_active or _story_skip_requested or _story_aborted:
		return false
	if generation != _story_generation or not is_instance_valid(robot):
		return false
	var scene := get_tree().current_scene
	return is_instance_valid(scene) and scene.get_instance_id() == original_scene_id


func skip_story() -> void:
	if not _interlude_active:
		return
	_story_skip_requested = true
	_clear_story_motion()
	clear_dialogue()
	if is_instance_valid(_skip_hint):
		_skip_hint.hide()


func load_story_sequence(event_name: String) -> Array:
	if not FileAccess.file_exists(STORY_PATH):
		push_warning("RobotStory: Missing " + STORY_PATH)
		return []
	var parser := JSON.new()
	var result := parser.parse(FileAccess.get_file_as_string(STORY_PATH))
	if result != OK:
		push_error("RobotStory: JSON error on line " + str(parser.get_error_line()) + ": " + parser.get_error_message())
		return []
	var parsed: Variant = parser.data
	if not parsed is Dictionary:
		push_error("RobotStory: Expected a JSON object.")
		return []
	var sequence: Variant = parsed.get(event_name, [])
	if not sequence is Array:
		push_error("RobotStory: Sequence must be an array: " + event_name)
		return []
	return sequence


# ============================================================
# DIALOGUE SCREEN LAYOUT
# ============================================================

func set_interlude_layout(
	value: bool,
	text_only: bool = false
) -> void:

	if not is_instance_valid(_label):
		return

	var centred: bool = value and text_only

	if centred:
		# Standalone text in the middle.
		_label.anchor_left = 0.15
		_label.anchor_right = 0.85
		_label.anchor_top = 0.30
		_label.anchor_bottom = 0.70

		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

		_label.add_theme_font_size_override(
			"font_size", 32
		)

	else:
		# Robot dialogue at the top.
		_label.anchor_left = 0.10
		_label.anchor_right = 0.90
		_label.anchor_top = 0.04
		_label.anchor_bottom = 0.22

		_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP

		_label.add_theme_font_size_override(
			"font_size", 24
		)

	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_label.offset_left = 0.0
	_label.offset_right = 0.0
	_label.offset_top = 0.0
	_label.offset_bottom = 0.0

	# Create the skip instruction if required.
	if not is_instance_valid(_skip_hint):
		if not value:
			return

		_skip_hint = Label.new()
		_skip_hint.name = "SkipHint"

		_label.get_parent().add_child(_skip_hint)

		_skip_hint.anchor_left = 0.10
		_skip_hint.anchor_right = 0.90
		_skip_hint.anchor_top = 0.90
		_skip_hint.anchor_bottom = 0.97

		_skip_hint.offset_left = 0.0
		_skip_hint.offset_right = 0.0
		_skip_hint.offset_top = 0.0
		_skip_hint.offset_bottom = 0.0

		_skip_hint.horizontal_alignment = (
			HORIZONTAL_ALIGNMENT_CENTER
		)

		_skip_hint.mouse_filter = (
			Control.MOUSE_FILTER_IGNORE
		)

		_skip_hint.add_theme_font_size_override(
			"font_size", 16
		)

		_skip_hint.add_theme_color_override(
			"font_color",
			Color(0.20, 0.34, 0.46, 0.55)
		)

		_skip_hint.text = "Space: reveal / continue    |    Esc: skip sequence"

	_skip_hint.visible = value


# Public authoring interface. No campaign or puzzle changes required.
func is_story_running() -> bool:
	return _interlude_active


func get_story_robot() -> RobotBehaviour:
	_sync_scene()
	return robot


# ============================================================
# PARALLEL GROUPS
# ============================================================

func validate_story_commands(commands: Array) -> String:
	var channels: Dictionary = {}
	var group_has_text: bool = false
	var group_size: int = 0
	for i in range(commands.size()):
		if not commands[i] is Dictionary:
			return "Step %d is not a command." % (i + 1)
		var step: Dictionary = commands[i]
		if i == 0 or not bool(step.get("with_previous", false)):
			channels.clear()
			group_has_text = false
			group_size = 0
		group_size += 1
		var command: String = str(step.get("command", ""))
		var side: String = str(step.get("side", "both" if command == "spin" else "right"))
		var used: Array[String] = []
		match command:
			"move", "leave":
				used.append("flight")
			"say":
				used.append("dialogue")
				# An opted-in talking gesture can use the door arm.
				if bool(step.get("talking", false)):
					used.append("right arm")
			"text":
				group_has_text = true
			"emotion":
				used.append("emotion")
			"body_turn":
				used.append("body yaw")
			"look":
				used.append("gaze")
			"gesture":
				if str(step.get("name", "nod_yes")) not in ["nod_yes", "shake_no", "double_nod", "confused_look"]:
					return "Step %d: Unknown gesture." % (i + 1)
				used.append("gaze")
			"point", "arm":
				if side not in ["left", "right"]:
					return "Step %d: Choose left or right arm." % (i + 1)
				used.append(side + " arm")
			"spin":
				if side not in ["left", "right", "both"]:
					return "Step %d: Invalid wrist side." % (i + 1)
				if side in ["left", "both"]:
					used.append("left wrist")
				if side in ["right", "both"]:
					used.append("right wrist")
			"action":
				if str(step.get("name", "")) == "fumble_door":
					used.append("right arm")
			"wait":
				pass
			_:
				return "Step %d: Unknown command %s." % [i + 1, command]
		if group_has_text and group_size > 1:
			return "Step %d: Standalone text must be in its own group." % (i + 1)
		for channel in used:
			if channels.has(channel):
				return "Step %d: Two simultaneous commands control %s." % [i + 1, channel]
			channels[channel] = true
	return ""


func _execute_group(commands: Array, first: int, end: int, event_name: String, original_scene_id: int, generation: int) -> bool:
	var jobs: Array[Dictionary] = []
	for i in range(first, end):
		if not story_is_active(original_scene_id, generation):
			return false
		var job: Dictionary = {"done": false, "ok": false}
		jobs.append(job)
		# Start without awaiting so the following command starts in the same frame.
		_run_group_job(commands[i], event_name, i, original_scene_id, generation, job)
		if bool(job["done"]) and not bool(job["ok"]):
			_story_aborted = true
			return false
	while story_is_active(original_scene_id, generation):
		var all_done: bool = true
		for job in jobs:
			if not bool(job["done"]):
				all_done = false
			elif not bool(job["ok"]):
				_story_aborted = true
				return false
		if all_done:
			return true
		await get_tree().process_frame
	return false


func _run_group_job(step: Dictionary, event_name: String, index: int, original_scene_id: int, generation: int, job: Dictionary) -> void:
	var result: bool = await execute_story_command(step, event_name, index, original_scene_id, generation)
	job["ok"] = result
	job["done"] = true


# ============================================================
# TIMED ARM POSES (existing IK targets)
# ============================================================

func _story_find_node(method: String) -> Node:
	if not is_instance_valid(robot) or not is_instance_valid(robot.flight):
		return null
	for child in robot.flight.find_children("*", "", true, false):
		if child.has_method(method):
			return child
	return null


func _story_hand(side: String) -> Node3D:
	if not is_instance_valid(robot):
		return null
	var secondary: Node = robot.secondary_motion
	if is_instance_valid(secondary):
		var hand: Variant = secondary.get("left_hand" if side == "left" else "right_hand")
		if is_instance_valid(hand) and hand is Node3D:
			return hand as Node3D
	if is_instance_valid(robot.flight):
		var marker_name: String = "Hand_Target_L" if side == "left" else "Hand_Target_R"
		return robot.flight.find_child(marker_name, true, false) as Node3D
	return null


func _story_arm_pose(step: Dictionary, original_scene_id: int, generation: int) -> bool:
	if not _begin_arm_pose(step):
		return false
	var side: String = str(step.get("side", "right"))
	var duration: float = float(_arm_poses[side]["duration"])
	var completed: bool = await story_wait(duration, original_scene_id, generation)
	# Never erase a new pose belonging to another performance.
	if generation == _story_generation and _arm_poses.has(side):
		_release_arm(side)
	return completed


# Shared setup for timed playback and held editor previews.
func _begin_arm_pose(step: Dictionary, live_preview: bool = false) -> bool:
	var side: String = str(step.get("side", "right"))
	var hand: Node3D = _story_hand(side)
	if not is_instance_valid(hand):
		push_warning("RobotStory: Missing " + side + " hand target.")
		return false
	if _arm_poses.has(side):
		push_warning("RobotStory: Arm already controlled: " + side)
		return false
	var skeleton: Skeleton3D = null
	var parent: Node = hand.get_parent()
	while parent != null:
		if parent is Skeleton3D:
			skeleton = parent as Skeleton3D
			break
		parent = parent.get_parent()
	if not is_instance_valid(skeleton):
		push_warning("RobotStory: Hand target must be beneath Skeleton3D.")
		return false
	var suffix: String = ".L" if side == "left" else ".R"
	var shoulder: int = skeleton.find_bone("Arm2" + suffix)
	var reach: float = 0.0
	for bone_name in ["Arm3", "Arm4", "Wrist"]:
		var bone_id: int = skeleton.find_bone(bone_name + suffix)
		if bone_id < 0:
			push_warning("RobotStory: Missing arm bone " + bone_name + suffix)
			return false
		reach += skeleton.get_bone_rest(bone_id).origin.length()
	if shoulder < 0 or reach <= 0.001:
		push_warning("RobotStory: Arm chain could not be measured.")
		return false
	# The door gesture owns the right hand. Do not start a competing pose.
	if side == "right" and is_instance_valid(robot.door_gesture):
		var door: Node = robot.door_gesture
		if door.is_fumbling():
			push_warning("RobotStory: Right hand busy with the door. Wait for it first.")
			return false
		_door_settings = {"node": door, "automatic_fumbling": door.get("automatic_fumbling"), "automatic_flight_recovery": door.get("automatic_flight_recovery")}
		if _door_settings["automatic_fumbling"] != null:
			door.set("automatic_fumbling", false)
		if _door_settings["automatic_flight_recovery"] != null:
			door.set("automatic_flight_recovery", false)
	var duration: float = maxf(0.1, float(step.get("seconds", 2.0)))
	var blend: float = clampf(float(step.get("blend", 0.6)), 0.01, duration * 0.5)
	var pose: Dictionary = {"hand": hand, "skeleton": skeleton, "shoulder": shoulder, "reach": reach, "rest": hand.position,
		"step": step.duplicate(true), "start": Time.get_ticks_msec(), "duration": duration, "blend": blend, "live_preview": live_preview,
		"smoothed_position": hand.position, "smoothed_velocity": Vector3.ZERO}
	_arm_poses[side] = pose
	return true


func _arm_base(pose: Dictionary) -> Vector3:
	var base: Vector3 = pose["rest"]
	var secondary: Node = robot.secondary_motion if is_instance_valid(robot) else null
	if is_instance_valid(secondary) and secondary.has_method("get_base_hand_position"):
		var value: Variant = secondary.call("get_base_hand_position", pose["hand"])
		if value is Vector3:
			base = value
	return base


# Quintic ease: zero velocity and acceleration at both ends of a blend.
func _arm_ease(progress: float) -> float:
	var t: float = clampf(progress, 0.0, 1.0)
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


func _update_story_arm_poses(delta: float) -> void:
	if not is_instance_valid(robot):
		return
	for side in _arm_poses.keys():
		var pose: Dictionary = _arm_poses[side]
		var hand: Node3D = pose["hand"]
		var skeleton: Skeleton3D = pose["skeleton"]
		if not is_instance_valid(hand) or not is_instance_valid(skeleton):
			continue
		var parent: Node3D = hand.get_parent() as Node3D
		if parent == null:
			continue
		var step: Dictionary = pose["step"]
		var base: Vector3 = _arm_base(pose)
		var desired: Vector3 = base
		if str(step.get("command", "")) == "arm":
			desired += Vector3(float(step.get("x", 0.0)), float(step.get("y", 0.2)), float(step.get("z", 0.0)))
		else:
			# Camera-relative pointing. The target follows the moving robot.
			var camera: Camera3D = hand.get_viewport().get_camera_3d()
			var direction: Vector3
			var strength: float = 1.0
			if str(step.get("direction_mode", "vector")) == "angles":
				var azimuth: float = deg_to_rad(float(step.get("azimuth_degrees", 0.0)))
				var elevation: float = deg_to_rad(float(step.get("elevation_degrees", 0.0)))
				direction = Vector3(cos(elevation) * cos(azimuth), sin(elevation), cos(elevation) * sin(azimuth))
			else:
				direction = Vector3(float(step.get("x", 1.0)), -float(step.get("y", 0.0)), float(step.get("z", 0.0)))
				# A near-zero vector must not suddenly request full reach.
				strength = smoothstep(0.0, 0.15, direction.length())
			if direction.length_squared() > 0.00000001:
				var camera_basis: Basis = camera.global_transform.basis.orthonormalized() if is_instance_valid(camera) else skeleton.global_transform.basis.orthonormalized()
				var local_direction: Vector3 = (skeleton.global_transform.basis.inverse() * (camera_basis * direction)).normalized()
				var origin: Vector3 = skeleton.get_bone_global_pose(int(pose["shoulder"])).origin
				var distance: float = float(pose["reach"]) * clampf(float(step.get("reach", 0.75)), 0.1, 0.95)
				var point_target: Vector3 = parent.to_local(skeleton.to_global(origin + local_direction * distance))
				desired = base.lerp(point_target, strength)

		if bool(pose.get("live_preview", false)):
			# Exact critically damped spring for a stationary target over this
			# frame. Keep the independent state even though SecondaryMotion
			# writes to the actual Marker3D earlier in the frame.
			var response: float = clampf(float(step.get("response_seconds", 0.2)), 0.02, 2.0)
			var omega: float = 2.0 / response
			var current: Vector3 = pose["smoothed_position"]
			var velocity: Vector3 = pose["smoothed_velocity"]
			var dt: float = maxf(delta, 0.0)
			var displacement: Vector3 = current - desired
			var movement: Vector3 = velocity + displacement * omega
			var decay: float = exp(-omega * dt)
			current = desired + (displacement + movement * dt) * decay
			velocity = (velocity - movement * omega * dt) * decay
			pose["smoothed_position"] = current
			pose["smoothed_velocity"] = velocity
			hand.position = current
		else:
			# Playback is deterministic and reaches neutral at the end of
			# the scheduled command. The existing IK constraints run next.
			var elapsed: float = float(Time.get_ticks_msec() - int(pose["start"])) / 1000.0
			var duration: float = float(pose["duration"])
			var blend: float = float(pose["blend"])
			var weight: float = _arm_ease(elapsed / blend) * _arm_ease((duration - elapsed) / blend)
			hand.position = base.lerp(desired, weight)


func _release_arm(side: String) -> void:
	if _arm_poses.has(side):
		var pose: Dictionary = _arm_poses[side]
		var hand: Node3D = pose["hand"]
		if is_instance_valid(hand):
			hand.position = _arm_base(pose)
		_arm_poses.erase(side)
	if side == "right" and not _door_settings.is_empty():
		var door: Node = _door_settings["node"]
		if is_instance_valid(door):
			for key in ["automatic_fumbling", "automatic_flight_recovery"]:
				if _door_settings[key] != null:
					door.set(key, _door_settings[key])
		_door_settings.clear()


# ============================================================
# TIMED WRIST SPIN (existing rotation modifier)
# ============================================================

func _story_spin(step: Dictionary, original_scene_id: int, generation: int) -> bool:
	var side: String = str(step.get("side", "both"))
	var wrist: Node = _story_find_node("spin_left_wrist")
	if not is_instance_valid(wrist) or not wrist.has_method("spin_right_wrist"):
		push_warning("RobotStory: Wrist rotation controller not found.")
		return false
	var sides: Array = ["left", "right"] if side == "both" else [side]
	for item in sides:
		if _wrist_spins.has(item):
			push_warning("RobotStory: Wrist already spinning: " + str(item))
			return false
	var speed: float = float(step.get("speed", 360.0))
	for item in sides:
		_wrist_spins[item] = wrist
		wrist.call("spin_" + str(item) + "_wrist", speed)
	var completed: bool = await story_wait(maxf(0.1, float(step.get("seconds", 2.0))), original_scene_id, generation)
	if generation == _story_generation:
		for item in sides:
			_stop_story_wrist(str(item))
	return completed


func _stop_story_wrist(side: String) -> void:
	if not _wrist_spins.has(side):
		return
	var wrist: Node = _wrist_spins[side]
	if is_instance_valid(wrist):
		wrist.call("spin_" + side + "_wrist", 0.0)
	_wrist_spins.erase(side)


func _clear_story_motion() -> void:
	_release_body_turn()
	_release_story_gaze()
	for side in _arm_poses.keys():
		_release_arm(str(side))
	for side in _wrist_spins.keys():
		_stop_story_wrist(str(side))


# ============================================================
# LIVE EDITOR PREVIEW - no timers or story coroutines.
# ============================================================

func clear_live_preview() -> void:
	if _live_preview_active:
		_clear_story_motion()
	_live_preview_active = false
	_live_flight_key.clear()
	_live_emotion = ""


# Only the editor calls this. Maintain current poses while controls change;
# release channels that are no longer in the selected step/group.
func preview_story_pose(commands: Array, preceding_body_turn: Dictionary = {}) -> String:
	_sync_scene()
	if _interlude_active:
		return "A timed story is running."
	if not is_instance_valid(robot) or not is_instance_valid(robot.flight):
		clear_live_preview()
		return "Robot flight controller not connected."
	var error: String = validate_story_commands(commands)
	if not error.is_empty():
		clear_live_preview()
		return error
	_live_preview_active = true
	var arms: Dictionary = {}
	var spins: Dictionary = {}
	var move: Dictionary = {}
	var mood: String = ""
	var gaze: Dictionary = {}
	var body_turn: Dictionary = preceding_body_turn
	for item in commands:
		var step: Dictionary = item
		match str(step.get("command", "")):
			"point", "arm":
				arms[str(step.get("side", "right"))] = step
			"spin":
				var side: String = str(step.get("side", "both"))
				var speed: float = float(step.get("speed", 360.0))
				if side in ["left", "both"]:
					spins["left"] = speed
				if side in ["right", "both"]:
					spins["right"] = speed
			"move":
				move = step
			"emotion":
				mood = str(step.get("value", "normal"))
			"body_turn":
				body_turn = step
			"look":
				gaze = step
			_:
				# Timed actions, dialogue and departure only play on request.
				pass

	if not body_turn.is_empty():
		if not _acquire_body_root():
			clear_live_preview()
			return "Body turn: model root beneath HoverMotion not found."
		_body_goal = _nearest_body_angle(_read_body_yaw(body_turn))
		_body_response = clampf(float(body_turn.get("response_seconds", 0.35)), 0.05, 2.0)
		_body_live = true
		_body_moving = false
		_body_releasing = false
	else:
		_release_body_turn()

	# Hold gaze even while editing a non-Look command, so the robot
	# does not chase the mouse while the author adjusts the sliders.
	if _acquire_story_gaze():
		_gaze_live = true
		_gaze_moving = false
		_gaze_goal = _read_look_angles(gaze) if not gaze.is_empty() else Vector2.ZERO
		_gaze_response = clampf(float(gaze.get("response_seconds", 0.35)), 0.05, 2.0)
	elif not gaze.is_empty():
		clear_live_preview()
		return "Head focus controller not found. Check RobotHeadInertia."

	# Releasing channels first also restores the door controller when needed.
	for side in _arm_poses.keys():
		if not arms.has(side):
			_release_arm(str(side))
	for side in _wrist_spins.keys():
		if not spins.has(side):
			_stop_story_wrist(str(side))

	for side in arms.keys():
		var step: Dictionary = arms[side]
		if _arm_poses.has(side):
			var pose: Dictionary = _arm_poses[side]
			pose["step"] = step.duplicate(true)
		else:
			if not _begin_arm_pose(step, true):
				clear_live_preview()
				return "Cannot hold %s arm. Check hand target or wait for door gesture." % str(side)

	if not spins.is_empty():
		var wrist: Node = _story_find_node("spin_left_wrist")
		if not is_instance_valid(wrist) or not wrist.has_method("spin_right_wrist"):
			clear_live_preview()
			return "Wrist rotation controller not found."
		for side in spins.keys():
			_wrist_spins[side] = wrist
			wrist.call("spin_" + str(side) + "_wrist", float(spins[side]))

	if mood in ["normal", "angry", "excited"] and mood != _live_emotion:
		robot.set_emotion(mood)
	_live_emotion = mood
	if not move.is_empty():
		var destination := Vector2(float(move.get("x", 0.5)), float(move.get("y", 0.5)))
		var depth: float = maxf(0.1, float(move.get("depth", 9.0)))
		var flight_key: Array = [destination, depth]
		# Do not restart the same flight while editing an arm or wrist.
		if flight_key != _live_flight_key:
			robot.flight.set_idle_roaming(false)
			robot.flight.fly_to(destination, depth)
			_live_flight_key = flight_key
	else:
		_live_flight_key.clear()
	return ""


# ============================================================
# SCRIPTED GAZE (existing RobotHeadInertia focus API)
# ============================================================

func _acquire_story_gaze() -> bool:
	if is_instance_valid(_gaze_head) and is_instance_valid(_gaze_marker) and is_instance_valid(_gaze_camera):
		return true
	_release_story_gaze()
	var head: Node3D = _story_find_node("set_focus_target") as Node3D
	if not is_instance_valid(head) or not head.has_method("clear_focus_target"):
		return false
	var camera: Camera3D = head.get_viewport().get_camera_3d()
	if not is_instance_valid(camera) or not (head.get_parent() is Node3D):
		return false
	_gaze_head = head
	_gaze_camera = camera
	# Different revisions of RobotHeadInertia use different names for
	# mouse tracking. Save the actual boolean(s), then restore them later.
	for property in head.get_property_list():
		var key: String = str(property.get("name", ""))
		var lower: String = key.to_lower()
		if int(property.get("type", TYPE_NIL)) == TYPE_BOOL and lower.contains("mouse") and (lower.contains("track") or lower.contains("follow") or lower.contains("look")):
			_gaze_saved_mouse[key] = head.get(key)
			head.set(key, false)
		if lower == "focus_tracking_distance":
			_gaze_tracking_distance = maxf(0.01, float(head.get(key)))
		if lower == "focus_target" or lower == "_focus_target":
			_gaze_focus_property = key
	_gaze_marker = Marker3D.new()
	_gaze_marker.name = "StoryGazeTarget"
	head.get_parent().add_child(_gaze_marker)
	_gaze_angles = Vector2.ZERO
	_gaze_goal = Vector2.ZERO
	_gaze_velocity = Vector2.ZERO
	_gaze_live = false
	_gaze_moving = false
	_position_story_gaze_marker()
	head.call("set_focus_target", _gaze_marker)
	return true


func _release_story_gaze() -> void:
	_gesture_active = false
	if is_instance_valid(_gaze_head):
		if is_instance_valid(_gaze_marker):
			# The conditional clear preserves another controller's target.
			_gaze_head.call("clear_focus_target", _gaze_marker)
		for key in _gaze_saved_mouse.keys():
			_gaze_head.set(key, _gaze_saved_mouse[key])
	if is_instance_valid(_gaze_marker):
		_gaze_marker.queue_free()
	_gaze_head = null
	_gaze_marker = null
	_gaze_camera = null
	_gaze_saved_mouse.clear()
	_gaze_focus_property = ""
	_gaze_tracking_distance = 0.35
	_gaze_live = false
	_gaze_moving = false
	_gaze_angles = Vector2.ZERO
	_gaze_goal = Vector2.ZERO
	_gaze_velocity = Vector2.ZERO


func _read_look_angles(step: Dictionary) -> Vector2:
	# Positive yaw = screen right; positive pitch = screen up.
	return Vector2(clampf(float(step.get("yaw", 0.0)), -60.0, 60.0), clampf(float(step.get("pitch", 0.0)), -45.0, 45.0))


func _story_look(step: Dictionary, original_scene_id: int, generation: int) -> bool:
	if not story_is_active(original_scene_id, generation):
		return false
	if not _acquire_story_gaze():
		push_warning("RobotStory: Look needs the existing head focus controller.")
		return false
	_gaze_live = false
	_gaze_from = _gaze_angles
	_gaze_goal = _read_look_angles(step)
	_gaze_elapsed = 0.0
	_gaze_duration = maxf(0.05, float(step.get("seconds", 1.0)))
	_gaze_moving = true
	while story_is_active(original_scene_id, generation) and _gaze_moving:
		await get_tree().process_frame
	if not story_is_active(original_scene_id, generation):
		return false
	# Retain the completed look until another Look or sequence cleanup.
	return await story_wait(float(step.get("hold_seconds", 0.0)), original_scene_id, generation)


# Play a reusable gesture relative to the preceding Look command.
# Head collision and the existing focus controller still own the final pose.
func _story_gesture(step: Dictionary, original_scene_id: int, generation: int) -> bool:
	if not story_is_active(original_scene_id, generation):
		return false
	if not _acquire_story_gaze():
		push_warning("RobotStory: Gesture needs the head focus controller.")
		return false
	_gaze_live = false
	_gaze_moving = false
	_gaze_velocity = Vector2.ZERO
	_gesture_base = _gaze_angles
	_gesture_name = str(step.get("name", "nod_yes"))
	_gesture_strength = clampf(float(step.get("strength", 12.0)), 0.0, 30.0)
	_gesture_cycle = clampf(float(step.get("seconds", 1.6)), 0.35, 10.0)
	_gesture_repetitions = clampi(int(step.get("repetitions", 2 if _gesture_name == "double_nod" else 1)), 1, 8)
	_gesture_elapsed = 0.0
	_gesture_active = true
	while story_is_active(original_scene_id, generation) and _gesture_active:
		await get_tree().process_frame
	if not story_is_active(original_scene_id, generation):
		return false
	# Let the original head controller settle after the requested motion.
	return await story_wait(clampf(float(step.get("settle_seconds", 0.4)), 0.0, 5.0), original_scene_id, generation)


func _gesture_offset(phase: float) -> Vector2:
	var t: float = clampf(phase, 0.0, 1.0)
	var nod: float = 0.5 * (1.0 - cos(TAU * t))
	match _gesture_name:
		"shake_no":
			# Ease the overall side-to-side swing in and out.
			var envelope: float = _arm_ease(t / 0.2) * _arm_ease((1.0 - t) / 0.2)
			return Vector2(-sin(TAU * t) * envelope * _gesture_strength, 0.0)
		"confused_look":
			# Turn aside with a slight upward glance, then return.
			var turn: float = _arm_ease(t / 0.35) * _arm_ease((1.0 - t) / 0.35)
			return Vector2(turn * _gesture_strength, turn * _gesture_strength * 0.35)
		_:
			# Positive pitch means up; a nod dips down then returns.
			return Vector2(0.0, -nod * _gesture_strength)


func _update_story_gaze(delta: float) -> void:
	if not is_instance_valid(_gaze_head) or not is_instance_valid(_gaze_marker) or not is_instance_valid(_gaze_camera):
		_gaze_moving = false
		_gesture_active = false
		return
	var dt: float = maxf(delta, 0.0)
	if _gesture_active:
		_gesture_elapsed += dt
		var total: float = _gesture_cycle * float(_gesture_repetitions)
		if _gesture_elapsed >= total:
			_gaze_angles = _gesture_base
			_gaze_goal = _gesture_base
			_gesture_active = false
		else:
			var phase: float = fposmod(_gesture_elapsed, _gesture_cycle) / _gesture_cycle
			var desired: Vector2 = _gesture_base + _gesture_offset(phase)
			_gaze_angles = Vector2(clampf(desired.x, -60.0, 60.0), clampf(desired.y, -45.0, 45.0))
	elif _gaze_live:
		# Exact critically damped spring, matching the smooth arm preview.
		var omega: float = 2.0 / maxf(_gaze_response, 0.05)
		var displacement: Vector2 = _gaze_angles - _gaze_goal
		var movement: Vector2 = _gaze_velocity + displacement * omega
		var decay: float = exp(-omega * dt)
		_gaze_angles = _gaze_goal + (displacement + movement * dt) * decay
		_gaze_velocity = (_gaze_velocity - movement * omega * dt) * decay
	elif _gaze_moving:
		_gaze_elapsed += dt
		var progress: float = clampf(_gaze_elapsed / _gaze_duration, 0.0, 1.0)
		_gaze_angles = _gaze_from.lerp(_gaze_goal, _arm_ease(progress))
		if progress >= 1.0:
			_gaze_angles = _gaze_goal
			_gaze_moving = false
	_position_story_gaze_marker()
	# Door focus can otherwise replace the scripted target. An explicit
	# performance owns gaze; do not restart a focus blend unnecessarily.
	if not _gaze_focus_property.is_empty():
		if _gaze_head.get(_gaze_focus_property) != _gaze_marker:
			_gaze_head.call("set_focus_target", _gaze_marker)
	elif _gaze_head.has_method("is_focusing"):
		if not bool(_gaze_head.call("is_focusing")):
			_gaze_head.call("set_focus_target", _gaze_marker)


func _position_story_gaze_marker() -> void:
	if not is_instance_valid(_gaze_head) or not is_instance_valid(_gaze_camera) or not is_instance_valid(_gaze_marker):
		return
	var center: Vector3 = _gaze_head.global_position
	if _gaze_head.has_method("get_head_center"):
		var result: Variant = _gaze_head.call("get_head_center")
		if result is Vector3:
			center = result
	# Feed a camera-relative focus marker to the original controller.
	# The original controller's yaw/pitch limits remain authoritative.
	var pixels: Vector2 = _gaze_camera.unproject_position(center)
	var height: float = _gaze_camera.get_viewport().get_visible_rect().size.y
	var offset: Vector2 = Vector2(tan(deg_to_rad(_gaze_angles.x)), -tan(deg_to_rad(_gaze_angles.y))) * height * _gaze_tracking_distance
	var depth: float = maxf(0.1, -_gaze_camera.to_local(center).z)
	_gaze_marker.global_position = _gaze_camera.project_position(pixels + offset, depth)


# ============================================================
# BODY TURN - independent of flight tilt and head IK
# ============================================================

func _acquire_body_root() -> bool:
	if is_instance_valid(_body_root):
		return true
	if not is_instance_valid(robot) or not is_instance_valid(robot.flight):
		return false
	# Identify the model using its real head controller, not an arbitrary
	# Skeleton3D (the robot may also contain cable armatures).
	var head: Node = _story_find_node("get_head_center")
	if not is_instance_valid(head):
		return false
	var model: Node = head
	while model != null and model.get_parent() != robot.flight:
		model = model.get_parent()
	if not (model is Node3D):
		return false
	_body_root = model as Node3D
	# Capture the authored orientation, including scale. Never overwrite
	# the flight node itself or rotate individual IK bones here.
	_body_rest_basis = _body_root.basis
	_body_yaw = 0.0
	_body_goal = 0.0
	_body_velocity = 0.0
	return true


func _read_body_yaw(step: Dictionary) -> float:
	return clampf(float(step.get("yaw", 25.0)), -180.0, 180.0)


func _nearest_body_angle(target: float) -> float:
	# Shortest path, including across the -180/180 seam.
	return _body_yaw + wrapf(target - _body_yaw, -180.0, 180.0)


func _story_body_turn(step: Dictionary, original_scene_id: int, generation: int) -> bool:
	if not story_is_active(original_scene_id, generation):
		return false
	if not _acquire_body_root():
		push_warning("RobotStory: Body turn needs the model beneath HoverMotion.")
		return false
	_body_releasing = false
	_body_live = false
	_body_velocity = 0.0
	_body_from = _body_yaw
	_body_goal = _nearest_body_angle(_read_body_yaw(step))
	_body_elapsed = 0.0
	_body_duration = clampf(float(step.get("seconds", 1.2)), 0.05, 60.0)
	_body_moving = true
	while story_is_active(original_scene_id, generation) and _body_moving:
		await get_tree().process_frame
	return story_is_active(original_scene_id, generation) and is_instance_valid(_body_root)


func _update_body_turn(delta: float) -> void:
	if not is_instance_valid(_body_root):
		_body_moving = false
		_body_live = false
		_body_releasing = false
		return
	var dt: float = maxf(delta, 0.0)
	if _body_live:
		var omega: float = 2.0 / maxf(_body_response, 0.05)
		var displacement: float = _body_yaw - _body_goal
		var movement: float = _body_velocity + displacement * omega
		var decay: float = exp(-omega * dt)
		_body_yaw = _body_goal + (displacement + movement * dt) * decay
		_body_velocity = (_body_velocity - movement * omega * dt) * decay
	elif _body_moving:
		_body_elapsed += dt
		var progress: float = clampf(_body_elapsed / _body_duration, 0.0, 1.0)
		_body_yaw = lerpf(_body_from, _body_goal, _arm_ease(progress))
		if progress >= 1.0:
			_body_yaw = _body_goal
			_body_moving = false
	# Compose yaw with the original model transform, without accumulating
	# rotation or stripping its scale. Hover tilt is inherited from above.
	_body_root.basis = Basis(Vector3.UP, deg_to_rad(_body_yaw)) * _body_rest_basis
	if _body_releasing and absf(_body_yaw - _body_goal) < 0.01 and absf(_body_velocity) < 0.05:
		_release_body_turn(true)


func _release_body_turn(immediate: bool = false) -> void:
	if not is_instance_valid(_body_root):
		_body_root = null
		_body_live = false
		_body_moving = false
		_body_releasing = false
		return
	if immediate:
		_body_root.basis = _body_rest_basis
		_body_root = null
		_body_yaw = 0.0
		_body_goal = 0.0
		_body_velocity = 0.0
		_body_live = false
		_body_moving = false
		_body_releasing = false
		return
	if _body_releasing:
		return
	# Cleanup is smooth, even when a sequence is skipped on screen.
	_body_goal = _nearest_body_angle(0.0)
	_body_response = 0.35
	_body_live = true
	_body_moving = false
	_body_releasing = true
