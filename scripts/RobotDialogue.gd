extends CanvasLayer
## Excitable Mediums: event-driven, offline robot dialogue for Godot 4.3.
## Add this script as an Autoload named RobotDialogue.

signal emotion_requested(emotion: String)
signal line_started(line_id: String, event_name: String)
signal line_finished(line_id: String)

const DATA_PATH := "res://dialogue/robot_lines.json"
const MAX_QUEUE := 3
const CHARACTERS_PER_SECOND := 38.0
const FADE_SECONDS := 0.30
const IDLE_TRIGGER_SECONDS := 45.0

enum State { IDLE, TYPING, HOLDING, FADING }

var personality: String = "normal"
var _lines: Array[Dictionary] = []
var _queue: Array[Dictionary] = []
var _queued_ids: Dictionary = {}
var _shown_once: Dictionary = {}
var _last_shown: Dictionary = {}
var _current: Dictionary = {}
var _state: State = State.IDLE
var _elapsed: float = 0.0
var _idle_elapsed: float = 0.0
var _idle_triggered: bool = false
var _panel: PanelContainer
var _label: Label


func _ready() -> void:
	layer = 1  # Game canvas is 0; put the robot on CanvasLayer 2.
	_create_ui()
	_load_lines()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton or event is InputEventKey:
		_idle_elapsed = 0.0
		_idle_triggered = false


func _process(delta: float) -> void:
	_idle_elapsed += delta
	if not _idle_triggered and _idle_elapsed >= IDLE_TRIGGER_SECONDS:
		_idle_triggered = true
		trigger("idle")

	if _state == State.IDLE:
		return

	_elapsed += delta
	match _state:
		State.TYPING:
			_label.visible_characters = mini(_label.text.length(), int(_elapsed * CHARACTERS_PER_SECOND))
			if _label.visible_characters >= _label.text.length():
				_state = State.HOLDING
				_elapsed = 0.0
		State.HOLDING:
			var hold_time: float = clampf(float(_label.text.length()) / 18.0, 2.0, 5.0)
			if _elapsed >= hold_time:
				_state = State.FADING
				_elapsed = 0.0
		State.FADING:
			_panel.modulate.a = maxf(0.0, 1.0 - _elapsed / FADE_SECONDS)
			if _elapsed >= FADE_SECONDS:
				_finish_line()


## Fire an event such as "puzzle_failed", "level_011_start", or "idle".
func trigger(event_name: String) -> bool:
	var options: Array[Dictionary] = []
	for line in _lines:
		if str(line.get("event", "")) == event_name and _can_play(line):
			options.append(line)
	if options.is_empty():
		return false
	return _schedule(options.pick_random())


## Play an exact ID. force=true ignores personality, cooldown and once restrictions.
func say(line_id: String, force: bool = false) -> bool:
	for line in _lines:
		if str(line.get("id", "")) == line_id:
			if force or _can_play(line):
				return _schedule(line)
			return false
	push_warning("RobotDialogue: unknown line ID: " + line_id)
	return false


func set_personality(new_personality: String) -> void:
	if new_personality == personality:
		return
	personality = new_personality
	_queue.clear()
	_queued_ids.clear()
	trigger("personality_changed")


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
	return _label.text


func _can_play(line: Dictionary) -> bool:
	var id: String = str(line.get("id", ""))
	if id.is_empty() or id == current_line_id() or _queued_ids.has(id):
		return false
	var line_personality: String = str(line.get("personality", "any"))
	if line_personality != "any" and line_personality != personality:
		return false
	if bool(line.get("once", false)) and _shown_once.has(id):
		return false
	var now: float = float(Time.get_ticks_msec()) / 1000.0
	var cooldown: float = float(line.get("cooldown", 0.0))
	if now - float(_last_shown.get(id, -1000000.0)) < cooldown:
		return false
	return true


func _schedule(line: Dictionary) -> bool:
	var id: String = str(line.get("id", ""))
	if id == current_line_id() or _queued_ids.has(id):
		return false
	if _state == State.IDLE or int(line.get("priority", 0)) > int(_current.get("priority", 0)):
		_start_line(line)
		return true
	if _queue.size() >= MAX_QUEUE:
		return false
	_queue.append(line)
	_queued_ids[id] = true
	return true


func _start_line(line: Dictionary) -> void:
	_current = line
	_label.text = str(line.get("text", ""))
	_label.visible_characters = 0
	_panel.visible = true
	_panel.modulate.a = 1.0
	_elapsed = 0.0
	_state = State.TYPING
	var id: String = current_line_id()
	_last_shown[id] = float(Time.get_ticks_msec()) / 1000.0
	if bool(line.get("once", false)):
		_shown_once[id] = true
	emotion_requested.emit(str(line.get("emotion", "neutral")))
	line_started.emit(id, str(line.get("event", "")))


func _finish_line() -> void:
	var old_id: String = current_line_id()
	_panel.visible = false
	_current = {}
	_state = State.IDLE
	_elapsed = 0.0
	line_finished.emit(old_id)
	if not _queue.is_empty():
		var next_line: Dictionary = _queue.pop_front()
		_queued_ids.erase(str(next_line.get("id", "")))
		_start_line(next_line)


func _load_lines() -> void:
	if not FileAccess.file_exists(DATA_PATH):
		push_error("RobotDialogue: missing " + DATA_PATH)
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if not (parsed is Array):
		push_error("RobotDialogue: JSON must contain an array of dialogue objects.")
		return
	for item in parsed:
		if item is Dictionary and item.has("id") and item.has("text") and item.has("event"):
			_lines.append(item)
	print("RobotDialogue: loaded ", _lines.size(), " lines")


func _create_ui() -> void:
	var screen: Control = Control.new()
	screen.name = "DialogueScreen"
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = PanelContainer.new()
	_panel.name = "DialoguePanel"
	_panel.anchor_left = 0.18
	_panel.anchor_right = 0.82
	_panel.anchor_top = 0.78
	_panel.anchor_bottom = 0.93
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(_panel)

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.075, 0.15, 0.82)
	style.set_corner_radius_all(18)
	_panel.add_theme_stylebox_override("panel", style)

	var padding: MarginContainer = MarginContainer.new()
	padding.add_theme_constant_override("margin_left", 22)
	padding.add_theme_constant_override("margin_right", 22)
	padding.add_theme_constant_override("margin_top", 12)
	padding.add_theme_constant_override("margin_bottom", 12)
	_panel.add_child(padding)

	_label = Label.new()
	_label.name = "DialogueText"
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_label.add_theme_color_override("font_color", Color(0.86, 0.96, 1.0))
	_label.add_theme_font_size_override("font_size", 24)
	padding.add_child(_label)

	_panel.visible = false
