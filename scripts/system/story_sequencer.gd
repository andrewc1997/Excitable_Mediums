extends Node
## Runtime authoring tool for Godot 4.3. Run this scene with F6.
## Requires an instanced RobotLayer directly beneath this scene's root.

const STORY_PATH := "res://dialogue/robot_story.json"
const COMMANDS := ["move", "say", "text", "emotion", "wait", "action", "leave", "point", "arm", "spin", "look", "gesture", "body_turn"]

var _stories: Dictionary = {}
var _key: String = ""
var _index: int = -1
var _loaded: bool = false
var _dirty: bool = false
var _original_disk_text: String = ""
var _original_exists: bool = false
var _previewing: bool = false
var _placing: bool = false
var _previous_test_controls: bool = true
var _live_ready: bool = false
var _live_enabled: bool = true
var _live_group: bool = true

var _dock: PanelContainer
var _keys: OptionButton
var _new_key: LineEdit
var _list: ItemList
var _command_picker: OptionButton
var _fields: VBoxContainer
var _status: Label
var _placement_hint: Label
var _stop_button: Button
var _save_button: Button


func _ready() -> void:
	_previous_test_controls = RobotDialogue.enable_test_controls
	RobotDialogue.enable_test_controls = false
	_build_ui()
	_load_stories()
	# Let the existing RobotBehaviour finish deferred initialization.
	await get_tree().process_frame
	await get_tree().process_frame
	var character := RobotDialogue.get_story_robot()
	if not is_instance_valid(character) or not is_instance_valid(character.flight):
		_set_status("RobotLayer / RobotBehaviour not connected. Check scene setup.")
		return
	character.flight.set_idle_roaming(false)
	character.flight.fly_to(Vector2(0.65, 0.55), 9.0)
	_live_ready = true
	_refresh_live_preview()


func _exit_tree() -> void:
	if is_instance_valid(RobotDialogue):
		RobotDialogue.enable_test_controls = _previous_test_controls
		RobotDialogue.clear_live_preview()
		if _previewing:
			RobotDialogue.skip_story()


func _build_ui() -> void:
	# Plain preview background. Add your own PCB background later if desired.
	var background := CanvasLayer.new()
	background.layer = -10
	add_child(background)
	var colour := ColorRect.new()
	colour.color = Color("dce9f3")
	colour.mouse_filter = Control.MOUSE_FILTER_IGNORE
	background.add_child(colour)
	colour.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var ui := CanvasLayer.new()
	ui.layer = 100
	add_child(ui)
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_dock = PanelContainer.new()
	root.add_child(_dock)
	_dock.anchor_bottom = 1.0
	_dock.offset_left = 12.0
	_dock.offset_top = 12.0
	_dock.offset_right = 422.0
	_dock.offset_bottom = -12.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color("172633")
	style.set_corner_radius_all(10)
	_dock.add_theme_stylebox_override("panel", style)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	_dock.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	scroll.add_child(column)
	var title := Label.new()
	title.text = "Story Sequencer"
	title.add_theme_font_size_override("font_size", 24)
	column.add_child(title)
	var live := CheckBox.new()
	live.text = "Live preview while editing"
	live.button_pressed = _live_enabled
	column.add_child(live)
	live.toggled.connect(_set_live_enabled)
	var group := CheckBox.new()
	group.text = "Preview linked commands together"
	group.button_pressed = _live_group
	column.add_child(group)
	group.toggled.connect(_set_live_group)
	_button(column, "Bring robot into view", _bring_robot_into_view)
	_label_text(column, "Sequence / trigger")
	_keys = OptionButton.new()
	_keys.fit_to_longest_item = false
	_keys.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(_keys)
	_keys.item_selected.connect(_select_sequence)
	var new_row := _row(column)
	_new_key = LineEdit.new()
	_new_key.placeholder_text = "before_level_001"
	_new_key.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	new_row.add_child(_new_key)
	_button(new_row, "Add", _add_sequence)
	_button(new_row, "Rename", _rename_sequence)
	column.add_child(HSeparator.new())

	_label_text(column, "Commands (linked steps run together)")
	_list = ItemList.new()
	_list.custom_minimum_size = Vector2(0, 165)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(_list)
	_list.item_selected.connect(_select_step)
	var add_row := _row(column)
	_command_picker = OptionButton.new()
	for name in COMMANDS:
		_command_picker.add_item(name.replace("_", " ").capitalize())
	_command_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_row.add_child(_command_picker)
	_button(add_row, "Add command", _add_command)
	var edit_row := _row(column)
	_button(edit_row, "Up", _move_step.bind(-1))
	_button(edit_row, "Down", _move_step.bind(1))
	_button(edit_row, "Duplicate", _duplicate_step)
	_button(edit_row, "Delete", _delete_step)
	column.add_child(HSeparator.new())
	_fields = VBoxContainer.new()
	_fields.add_theme_constant_override("separation", 6)
	column.add_child(_fields)
	column.add_child(HSeparator.new())
	var preview_row := _row(column)
	_button(preview_row, "Play all", _preview.bind("all"))
	_button(preview_row, "Play step", _preview.bind("step"))
	_button(preview_row, "Play group", _preview.bind("group"))
	_save_button = _button(column, "Save story JSON", _save_stories)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 13)
	column.add_child(_status)

	_placement_hint = Label.new()
	root.add_child(_placement_hint)
	_placement_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_placement_hint.offset_top = 8.0
	_placement_hint.offset_bottom = 42.0
	_placement_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_placement_hint.add_theme_color_override("font_color", Color("264760"))
	_placement_hint.text = "Click or drag to position the robot. Enter / Esc: return to editor."
	_placement_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_placement_hint.hide()

	_stop_button = Button.new()
	_stop_button.text = "Stop preview"
	root.add_child(_stop_button)
	_stop_button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_stop_button.offset_left = -155.0
	_stop_button.offset_right = -12.0
	_stop_button.offset_top = -46.0
	_stop_button.offset_bottom = -12.0
	_stop_button.pressed.connect(RobotDialogue.skip_story)
	_stop_button.hide()


func _row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	parent.add_child(row)
	return row


func _button(parent: Control, title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _label_text(parent: Control, value: String) -> void:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)


func _set_status(message: String) -> void:
	if is_instance_valid(_status):
		_status.text = message


# ============================================================
# LOAD / SAVE: preserve all existing sequences and command fields.
# ============================================================

func _load_stories() -> void:
	_original_exists = FileAccess.file_exists(STORY_PATH)
	if _original_exists:
		var file := FileAccess.open(STORY_PATH, FileAccess.READ)
		if file == null:
			_set_status("Cannot read story file. Saving disabled.")
			_save_button.disabled = true
			return
		_original_disk_text = file.get_as_text()
		file.close()
		var parser := JSON.new()
		if parser.parse(_original_disk_text) != OK:
			_set_status("JSON error at line %d: %s. Saving disabled." % [parser.get_error_line(), parser.get_error_message()])
			_save_button.disabled = true
			return
		if not parser.data is Dictionary:
			_set_status("Story JSON must be an object. Saving disabled.")
			_save_button.disabled = true
			return
		_stories = parser.data
		for key in _stories.keys():
			if not _stories[key] is Array:
				_set_status("Invalid sequence: " + str(key) + ". Saving disabled.")
				_save_button.disabled = true
				return
	_loaded = true
	_refresh_keys("")
	_set_status("Loaded %d sequences. Preview does not save." % _stories.size())


func _save_stories() -> void:
	if not _loaded or _previewing or _placing:
		return
	for sequence_key in _stories.keys():
		var validation: String = RobotDialogue.validate_story_commands(_stories[sequence_key])
		if not validation.is_empty():
			_set_status(str(sequence_key) + ": " + validation)
			return
	# Refuse to overwrite changes made in an external editor since loading.
	var exists := FileAccess.file_exists(STORY_PATH)
	if exists != _original_exists:
		_set_status("Story file changed externally. Reopen this scene before saving.")
		return
	if exists:
		var reader := FileAccess.open(STORY_PATH, FileAccess.READ)
		if reader == null:
			_set_status("Cannot read existing story file. Nothing saved.")
			return
		var existing := reader.get_as_text()
		reader.close()
		if existing != _original_disk_text:
			_set_status("Story file changed externally. Reopen this scene before saving.")
			return
		var backup := FileAccess.open(STORY_PATH + ".bak", FileAccess.WRITE)
		if backup == null:
			_set_status("Could not create backup. Nothing saved.")
			return
		backup.store_string(existing)
		backup.flush()
		var backup_error := backup.get_error()
		backup.close()
		if backup_error != OK:
			_set_status("Backup write failed. Nothing saved.")
			return
	var contents := JSON.stringify(_stories, "\t", false) + "\n"
	var writer := FileAccess.open(STORY_PATH, FileAccess.WRITE)
	if writer == null:
		_set_status("Cannot write story JSON. Run from your writable Godot project.")
		return
	writer.store_string(contents)
	writer.flush()
	var write_error := writer.get_error()
	writer.close()
	if write_error != OK:
		_set_status("Write failed. Restore robot_story.json.bak if needed.")
		return
	_original_disk_text = contents
	_original_exists = true
	_dirty = false
	_save_button.text = "Save story JSON"
	_set_status("Saved all %d sequences. Previous file backed up if it existed." % _stories.size())


func _mark_dirty() -> void:
	_dirty = true
	_save_button.text = "Save story JSON *"
	_set_status("Unsaved changes")


# ============================================================
# SEQUENCES AND ORDERED COMMANDS
# ============================================================

func _refresh_keys(preferred: String) -> void:
	_keys.clear()
	var names: Array = _stories.keys()
	names.sort()
	var chosen := -1
	for name in names:
		_keys.add_item(str(name))
		if str(name) == preferred:
			chosen = _keys.item_count - 1
	if chosen == -1 and _keys.item_count > 0:
		chosen = 0
	if chosen >= 0:
		_keys.select(chosen)
		_select_sequence(chosen)
	else:
		_key = ""
		_refresh_steps(-1)


func _select_sequence(index: int) -> void:
	_key = _keys.get_item_text(index)
	_refresh_steps(0)


func _add_sequence() -> void:
	if not _loaded:
		return
	var key := _new_key.text.strip_edges()
	if key.is_empty() or _stories.has(key):
		_set_status("Enter a new, unique sequence name.")
		return
	_stories[key] = []
	_new_key.clear()
	_refresh_keys(key)
	_mark_dirty()


func _rename_sequence() -> void:
	if not _loaded or _key.is_empty():
		return
	var key := _new_key.text.strip_edges()
	if key.is_empty() or _stories.has(key):
		_set_status("Enter a new, unique sequence name to rename the selected sequence.")
		return
	_stories[key] = _stories[_key]
	_stories.erase(_key)
	_new_key.clear()
	_refresh_keys(key)
	_mark_dirty()


func _steps() -> Array:
	if _key.is_empty():
		return []
	return _stories.get(_key, [])


func _selected_step() -> Dictionary:
	var steps := _steps()
	if _index < 0 or _index >= steps.size() or not steps[_index] is Dictionary:
		return {}
	return steps[_index]


func _refresh_steps(preferred: int) -> void:
	_list.clear()
	var steps := _steps()
	for i in range(steps.size()):
		_list.add_item(_summary(steps[i], i))
	_index = -1
	if not steps.is_empty() and preferred >= 0:
		_index = clampi(preferred, 0, steps.size() - 1)
		_list.select(_index)
		_list.ensure_current_is_visible()
	_build_fields()


func _summary(value: Variant, index: int) -> String:
	if not value is Dictionary:
		return "%02d  Invalid command" % (index + 1)
	var step: Dictionary = value
	var command := str(step.get("command", "?"))
	var detail := ""
	match command:
		"move":
			detail = "%.2f, %.2f / depth %.1f" % [float(step.get("x", 0.5)), float(step.get("y", 0.5)), float(step.get("depth", 9.0))]
		"say", "text":
			detail = str(step.get("text", step.get("line_id", ""))).replace("\n", " ")
			if detail.length() > 33:
				detail = detail.substr(0, 30) + "..."
		"emotion":
			detail = str(step.get("value", "normal"))
		"wait":
			detail = str(step.get("seconds", 1.0)) + " sec"
		"action":
			detail = str(step.get("name", "blink"))
		"point", "arm":
			detail = "%s / %.1fs" % [str(step.get("side", "right")), float(step.get("seconds", 2.0))]
		"body_turn":
			detail = "Yaw %.1f deg / %.1fs" % [float(step.get("yaw", 25.0)), float(step.get("seconds", 1.2))]
		"gesture":
			detail = "%s / %.1fs per cycle" % [str(step.get("name", "nod_yes")).replace("_", " "), float(step.get("seconds", 1.6))]
		"look":
			detail = "Yaw %.1f / Pitch %.1f / %.1fs" % [float(step.get("yaw", 0.0)), float(step.get("pitch", 0.0)), float(step.get("seconds", 1.0))]
		"spin":
			detail = "%s / %.0f deg/s / %.1fs" % [str(step.get("side", "both")), float(step.get("speed", 360.0)), float(step.get("seconds", 2.0))]
	var prefix: String = "  + " if index > 0 and bool(step.get("with_previous", false)) else "  "
	return "%02d%s%s  %s" % [index + 1, prefix, command.replace("_", " ").to_upper(), detail]


func _select_step(index: int) -> void:
	_index = index
	_build_fields()


func _add_command() -> void:
	if not _loaded or _key.is_empty():
		_set_status("Create or select a sequence first.")
		return
	var command: String = COMMANDS[_command_picker.selected]
	var step: Dictionary = {"command": command}
	match command:
		"move":
			step.merge({"x": 0.5, "y": 0.5, "depth": 9.0, "wait": true})
		"say", "text":
			step["text"] = "New dialogue"
		"emotion":
			step["value"] = "normal"
		"wait":
			step["seconds"] = 1.0
		"action":
			step.merge({"name": "blink", "wait": true})
		"leave":
			step["wait"] = true
		"point":
			step.merge({"side": "right", "direction_mode": "angles", "azimuth_degrees": 0.0, "elevation_degrees": 0.0, "x": 1.0, "y": 0.0, "z": 0.0, "reach": 0.75, "seconds": 2.0, "blend": 0.6, "response_seconds": 0.2})
		"arm":
			step.merge({"side": "right", "x": 0.0, "y": 0.2, "z": 0.0, "seconds": 2.0, "blend": 0.6, "response_seconds": 0.2})
		"body_turn":
			step.merge({"yaw": 25.0, "seconds": 1.2, "response_seconds": 0.35})
		"gesture":
			step.merge({"name": "nod_yes", "strength": 12.0, "seconds": 1.6, "repetitions": 1, "settle_seconds": 0.4})
		"look":
			step.merge({"yaw": 0.0, "pitch": 0.0, "seconds": 1.0, "hold_seconds": 0.0, "response_seconds": 0.35})
		"spin":
			step.merge({"side": "both", "speed": 360.0, "seconds": 2.0})
	var steps := _steps()
	var position := _index + 1 if _index >= 0 else steps.size()
	steps.insert(position, step)
	_refresh_steps(position)
	_mark_dirty()


func _move_step(direction: int) -> void:
	var steps := _steps()
	var destination := _index + direction
	if _index < 0 or destination < 0 or destination >= steps.size():
		return
	var value: Variant = steps.pop_at(_index)
	steps.insert(destination, value)
	_refresh_steps(destination)
	_mark_dirty()


func _duplicate_step() -> void:
	var step := _selected_step()
	if step.is_empty():
		return
	_steps().insert(_index + 1, step.duplicate(true))
	_refresh_steps(_index + 1)
	_mark_dirty()


func _delete_step() -> void:
	var steps := _steps()
	if _index < 0 or _index >= steps.size():
		return
	steps.remove_at(_index)
	_refresh_steps(maxi(0, _index - 1))
	_mark_dirty()


# ============================================================
# COMMAND PROPERTIES: edit only known keys, keep other JSON intact.
# ============================================================

func _build_fields() -> void:
	for child in _fields.get_children():
		_fields.remove_child(child)
		child.queue_free()
	var step := _selected_step()
	if step.is_empty():
		_label_text(_fields, "Select a command to edit it.")
		_refresh_live_preview()
		return
	var command := str(step.get("command", ""))
	_label_text(_fields, "Selected: " + command.replace("_", " ").capitalize())
	if _index > 0:
		_check(step, "with_previous", "Run with previous step", false)
		_label_text(_fields, "Linked steps start together; next group waits for blocking commands.")
	match command:
		"move":
			_number(step, "x", "Screen X", 0.5, -2.0, 3.0, 0.01)
			_number(step, "y", "Screen Y", 0.5, -2.0, 3.0, 0.01)
			_number(step, "depth", "Camera depth", 9.0, 0.1, 100.0, 0.1)
			_check(step, "wait", "Wait for arrival", true)
			_number(step, "timeout", "Flight timeout (s)", 10.0, 0.1, 120.0, 0.5)
			_button(_fields, "Position robot on full screen", _begin_placement)
		"say", "text":
			_label_text(_fields, "Dialogue (top)" if command == "say" else "Standalone text (centre)")
			var edit := TextEdit.new()
			edit.custom_minimum_size = Vector2(0, 86)
			edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			edit.text = str(step.get("text", ""))
			_fields.add_child(edit)
			edit.text_changed.connect(func(): _change(step, "text", edit.text))
			if step.has("line_id"):
				_label_text(_fields, "Existing line_id: " + str(step["line_id"]) + " (inline text overrides it).")
			_number(step, "characters_per_second", "Characters / second", 38.0, 1.0, 200.0, 1.0)
			_check(step, "auto_advance", "Advance automatically", false)
			_number(step, "hold_seconds", "Hold if automatic (s)", 3.0, 0.0, 120.0, 0.1)
			if command == "say":
				_check(step, "talking", "Procedural talking gestures", false)
		"emotion":
			_choice(step, "value", ["normal", "excited", "angry"], "normal")
		"wait":
			_number(step, "seconds", "Seconds", 1.0, 0.0, 600.0, 0.1)
		"action":
			_choice(step, "name", ["blink", "fumble_door"], "blink")
			_check(step, "wait", "Wait for action (door)", true)
			_number(step, "timeout", "Door timeout (s)", 20.0, 0.1, 120.0, 0.5)
		"leave":
			_check(step, "wait", "Wait until off-screen", true)
		"point", "arm":
			_label_text(_fields, "Arm (robot's left/right)")
			_choice(step, "side", ["left", "right"], "right")
			if command == "point":
				_label_text(_fields, "Direction controls (camera-relative)")
				_choice(step, "direction_mode", ["angles", "vector"], "vector")
				if str(step.get("direction_mode", "vector")) == "angles":
					_label_text(_fields, "Azimuth: 0 right, 90 towards camera, 180 left. Elevation: positive up.")
					_number(step, "azimuth_degrees", "Azimuth (degrees)", 0.0, -180.0, 180.0, 0.1)
					_number(step, "elevation_degrees", "Elevation (degrees)", 0.0, -90.0, 90.0, 0.1)
				else:
					_label_text(_fields, "Vector: +X right, +Y down, +Z towards camera. Near zero, the arm relaxes.")
					_number(step, "x", "Direction X", 1.0, -1.0, 1.0, 0.001)
					_number(step, "y", "Direction Y", 0.0, -1.0, 1.0, 0.001)
					_number(step, "z", "Direction Z", 0.0, -1.0, 1.0, 0.001)
				_number(step, "reach", "Reach fraction", 0.75, 0.1, 0.95, 0.001)
			else:
				_label_text(_fields, "Offset from neutral hand target in its parent coordinates.")
				_number(step, "x", "Offset X", 0.0, -1.0, 1.0, 0.001)
				_number(step, "y", "Offset Y", 0.2, -1.0, 1.0, 0.001)
				_number(step, "z", "Offset Z", 0.0, -1.0, 1.0, 0.001)
			_number(step, "seconds", "Total duration (s)", 2.0, 0.1, 120.0, 0.1)
			_number(step, "blend", "Blend in/out (s)", 0.6, 0.01, 5.0, 0.01)
			_label_text(_fields, "Blend is limited to half the total duration.")
			_number(step, "response_seconds", "Live smoothing (s)", 0.2, 0.02, 1.0, 0.01)
		"body_turn":
			_label_text(_fields, "Turn the entire robot relative to its original forward orientation. Flight and head look remain independent.")
			_number(step, "yaw", "Body yaw (degrees)", 25.0, -180.0, 180.0, 0.1)
			_number(step, "seconds", "Turn duration (s)", 1.2, 0.05, 60.0, 0.05)
			_number(step, "response_seconds", "Live smoothing (s)", 0.35, 0.05, 2.0, 0.01)
			_label_text(_fields, "Holds this body angle through subsequent steps. Set yaw to zero to face forward again.")
			var presets := _row(_fields)
			for angle in [-35.0, 0.0, 35.0]:
				_button(presets, "%.0f deg" % angle, _set_body_preset.bind(step, angle))
		"gesture":
			_label_text(_fields, "Reusable head gesture. Returns to the preceding gaze.")
			_choice(step, "name", ["nod_yes", "shake_no", "double_nod", "confused_look"], "nod_yes")
			_number(step, "strength", "Strength (degrees)", 12.0, 0.0, 30.0, 0.1)
			_number(step, "seconds", "Seconds per cycle", 1.6, 0.35, 10.0, 0.05)
			_number(step, "repetitions", "Repetitions", 2.0 if str(step.get("name", "nod_yes")) == "double_nod" else 1.0, 1.0, 8.0, 1.0)
			_number(step, "settle_seconds", "Settle time (s)", 0.4, 0.0, 5.0, 0.05)
			_label_text(_fields, "Timed gesture: use Play step or Play group to see the motion.")
			_button(_fields, "Preview gesture", _preview.bind("step"))
		"look":
			_label_text(_fields, "Camera-relative gaze: positive yaw = right, positive pitch = up. Existing head limits apply.")
			_number(step, "yaw", "Yaw (degrees)", 0.0, -35.0, 35.0, 0.1)
			_number(step, "pitch", "Pitch (degrees)", 0.0, -25.0, 25.0, 0.1)
			_number(step, "seconds", "Turn duration (s)", 1.0, 0.05, 10.0, 0.05)
			_number(step, "hold_seconds", "Extra hold (s)", 0.0, 0.0, 60.0, 0.1)
			_number(step, "response_seconds", "Live smoothing (s)", 0.35, 0.05, 2.0, 0.01)
			_label_text(_fields, "Holds this gaze until another Look command or the sequence ends. Set yaw and pitch to zero to look forward.")
		"spin":
			_label_text(_fields, "Wrist")
			_choice(step, "side", ["left", "right", "both"], "both")
			_number(step, "speed", "Speed (degrees/s)", 360.0, -1440.0, 1440.0, 10.0)
			_number(step, "seconds", "Duration (s)", 2.0, 0.1, 120.0, 0.1)
		_:
			_label_text(_fields, "Unknown command. Preserved in JSON; cannot edit its properties here.")
	_refresh_live_preview()


func _number(step: Dictionary, key: String, title: String, fallback: float, minimum: float, maximum: float, increment: float) -> void:
	var row := _row(_fields)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = increment
	spin.allow_greater = true
	spin.allow_lesser = true
	spin.value = float(step.get(key, fallback))
	spin.custom_minimum_size.x = 100.0
	row.add_child(spin)
	spin.value_changed.connect(func(value: float): _change(step, key, value))
	var command: String = str(step.get("command", ""))
	if (command in ["point", "arm", "move"] and key in ["x", "y", "z", "reach", "depth", "azimuth_degrees", "elevation_degrees", "response_seconds", "blend"]) or (command == "spin" and key == "speed") or (command in ["look", "body_turn"] and key in ["yaw", "pitch", "seconds", "response_seconds"]) or (command == "gesture" and key in ["strength", "seconds"]):
		var slider := HSlider.new()
		slider.min_value = minimum
		slider.max_value = maximum
		slider.step = increment
		slider.allow_greater = true
		slider.allow_lesser = true
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.custom_minimum_size.y = 18.0
		# Shared Range makes dragging and numeric editing update the same value.
		spin.share(slider)
		_fields.add_child(slider)


func _check(step: Dictionary, key: String, title: String, fallback: bool) -> void:
	var check := CheckBox.new()
	check.text = title
	check.button_pressed = bool(step.get(key, fallback))
	_fields.add_child(check)
	check.toggled.connect(func(value: bool): _change(step, key, value))


func _choice(step: Dictionary, key: String, options: Array, fallback: String) -> void:
	var choice := OptionButton.new()
	var current := str(step.get(key, fallback))
	var values := options.duplicate()
	if not values.has(current):
		values.append(current)
	for value in values:
		choice.add_item(str(value))
	choice.select(values.find(current))
	_fields.add_child(choice)
	choice.item_selected.connect(func(index: int): _change(step, key, values[index]))


# Keep the current aiming direction when switching control styles.
func _convert_point_direction(step: Dictionary, mode: String) -> void:
	if mode == str(step.get("direction_mode", "vector")):
		return
	if mode == "angles":
		var direction := Vector3(float(step.get("x", 1.0)), -float(step.get("y", 0.0)), float(step.get("z", 0.0)))
		if direction.length_squared() < 0.00000001:
			direction = Vector3.RIGHT
		direction = direction.normalized()
		step["azimuth_degrees"] = rad_to_deg(atan2(direction.z, direction.x))
		step["elevation_degrees"] = rad_to_deg(asin(clampf(direction.y, -1.0, 1.0)))
	else:
		var azimuth: float = deg_to_rad(float(step.get("azimuth_degrees", 0.0)))
		var elevation: float = deg_to_rad(float(step.get("elevation_degrees", 0.0)))
		step["x"] = cos(elevation) * cos(azimuth)
		step["y"] = -sin(elevation)
		step["z"] = cos(elevation) * sin(azimuth)


func _change(step: Dictionary, key: String, value: Variant) -> void:
	if key == "direction_mode":
		_convert_point_direction(step, str(value))
	step[key] = value
	var changed_gesture: bool = key == "name" and str(step.get("command", "")) == "gesture"
	if changed_gesture:
		step["repetitions"] = 2 if str(value) == "double_nod" else 1
	if _index >= 0 and _index < _list.item_count:
		_list.set_item_text(_index, _summary(_selected_step(), _index))
	_mark_dirty()
	if key == "direction_mode" or changed_gesture:
		_build_fields()
	else:
		_refresh_live_preview()


# ============================================================
# LIVE PREVIEW
# ============================================================

func _set_body_preset(step: Dictionary, angle: float) -> void:
	_change(step, "yaw", angle)
	_build_fields()


func _set_live_enabled(value: bool) -> void:
	_live_enabled = value
	_refresh_live_preview()


func _set_live_group(value: bool) -> void:
	_live_group = value
	_refresh_live_preview()


func _bring_robot_into_view() -> void:
	var character := RobotDialogue.get_story_robot()
	if is_instance_valid(character) and is_instance_valid(character.flight):
		character.flight.set_idle_roaming(false)
		character.flight.fly_to(Vector2(0.72, 0.55), 9.0)
		_set_status("Preview position only. Story coordinates are unchanged.")


func _refresh_live_preview() -> void:
	if not _live_ready or _previewing or _placing:
		return
	if not _live_enabled:
		RobotDialogue.clear_live_preview()
		return
	var selected := _selected_step()
	if selected.is_empty():
		RobotDialogue.clear_live_preview()
		return
	var commands: Array = [selected.duplicate(true)]
	if _live_group:
		var steps := _steps()
		var first: int = _index
		var end: int = _index + 1
		while first > 0 and steps[first] is Dictionary and bool(steps[first].get("with_previous", false)):
			first -= 1
		while end < steps.size() and steps[end] is Dictionary and bool(steps[end].get("with_previous", false)):
			end += 1
		commands = steps.slice(first, end).duplicate(true)
	if not commands.is_empty() and commands[0] is Dictionary:
		commands[0].erase("with_previous")
	# Body yaw persists through subsequent commands. Carry the last authored
	# turn into the preview even when adjusting a later arm or Look step.
	var preceding_body_turn: Dictionary = {}
	var earlier_steps: Array = _steps()
	for i in range(_index - 1, -1, -1):
		var prior: Variant = earlier_steps[i]
		if prior is Dictionary and str(prior.get("command", "")) == "body_turn":
			preceding_body_turn = prior
			break
	var error: String = RobotDialogue.preview_story_pose(commands, preceding_body_turn)
	if not error.is_empty():
		_set_status("Live preview: " + error)


# ============================================================
# FULL-SCREEN POSITIONING AND SHARED PLAYBACK
# ============================================================

func _begin_placement() -> void:
	var step := _selected_step()
	var character := RobotDialogue.get_story_robot()
	if step.get("command", "") != "move" or not is_instance_valid(character) or not is_instance_valid(character.flight):
		_set_status("Select a move command and ensure the robot is connected.")
		return
	RobotDialogue.clear_live_preview()
	RobotDialogue.clear_dialogue()
	character.flight.set_idle_roaming(false)
	character.flight.fly_to(Vector2(float(step.get("x", 0.5)), float(step.get("y", 0.5))), float(step.get("depth", 9.0)))
	_placing = true
	_dock.hide()
	_placement_hint.show()


func _input(event: InputEvent) -> void:
	if not _placing:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_ENTER, KEY_ESCAPE]:
			_placing = false
			_placement_hint.hide()
			_dock.show()
			_build_fields()
			get_viewport().set_input_as_handled()
			return
	var pointer: bool = false
	if event is InputEventMouseButton:
		pointer = event.button_index == MOUSE_BUTTON_LEFT and event.pressed
	elif event is InputEventMouseMotion:
		pointer = (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if not pointer:
		return
	var character := RobotDialogue.get_story_robot()
	if not is_instance_valid(character) or not is_instance_valid(character.flight):
		return
	var size := get_viewport().get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var position := get_viewport().get_mouse_position() / size
	position = position.clamp(Vector2.ZERO, Vector2.ONE)
	var step := _selected_step()
	step["x"] = snappedf(position.x, 0.01)
	step["y"] = snappedf(position.y, 0.01)
	character.flight.fly_to(Vector2(float(step["x"]), float(step["y"])), float(step.get("depth", 9.0)))
	_list.set_item_text(_index, _summary(step, _index))
	_mark_dirty()
	get_viewport().set_input_as_handled()


func _preview(mode: String) -> void:
	if _previewing or _placing or RobotDialogue.is_story_running():
		return
	var character := RobotDialogue.get_story_robot()
	if not is_instance_valid(character) or not is_instance_valid(character.flight):
		_set_status("Cannot preview: robot flight controller not connected.")
		return
	var commands: Array = _steps().duplicate(true)
	if mode in ["step", "group"]:
		var selected := _selected_step()
		if selected.is_empty():
			return
		if mode == "step":
			commands = [selected.duplicate(true)]
		else:
			for entry in commands:
				if not entry is Dictionary:
					_set_status("Sequence contains an invalid command.")
					return
			var first: int = _index
			var end: int = _index + 1
			while first > 0 and bool(commands[first].get("with_previous", false)):
				first -= 1
			while end < commands.size() and bool(commands[end].get("with_previous", false)):
				end += 1
			commands = commands.slice(first, end)
		commands[0].erase("with_previous")
	if commands.is_empty():
		_set_status("Add a command first.")
		return
	var validation: String = RobotDialogue.validate_story_commands(commands)
	if not validation.is_empty():
		_set_status(validation)
		return
	# Release focus so Enter/Space go to dialogue, not the last button.
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	RobotDialogue.clear_live_preview()
	_previewing = true
	_dock.hide()
	_stop_button.show()
	await RobotDialogue.play_story_commands("editor_" + _key, commands)
	if not is_inside_tree():
		return
	_previewing = false
	_stop_button.hide()
	_dock.show()
	_set_status("Preview ended. " + ("Unsaved changes remain." if _dirty else "No unsaved changes."))
	_refresh_live_preview()
