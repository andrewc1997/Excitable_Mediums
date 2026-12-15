
extends Node

@export_group("Music Settings")

@export var normal_music_volume_db: float = -15.0
@export var default_fade_duration: float = 3.0

@export_group("Sound Effect Library")

@export var sound_effects: Array[GameSoundEffect] = []
@export var max_simultaneous_sounds: int = 16
@export var sfx_bus: StringName = &"Master"

const SILENT_DB: float = -80.0

@onready var music_player: AudioStreamPlayer = $MusicPlayer
@onready var system_sfx: AudioStreamPlayer = $SystemSFX
@onready var ambient_sfx: AudioStreamPlayer = $AmbientSFX
@onready var robot_voice: AudioStreamPlayer = $RobotVoice
@onready var ui_sfx: AudioStreamPlayer = $UISFX

var _music_tween: Tween

var _sound_library: Dictionary = {}
var _last_played: Dictionary = {}
var _missing_sounds: Dictionary = {}
var _active_sounds: Array[AudioStreamPlayer] = []


func _ready() -> void:
	music_player.stop()
	music_player.volume_db = SILENT_DB

	rebuild_sound_library()


# ============================================================
# SOUND EFFECT LIBRARY
# ============================================================

func rebuild_sound_library() -> void:

	_sound_library.clear()
	_missing_sounds.clear()

	for effect in sound_effects:

		if effect == null:
			continue

		var key: String = effect.event_name.strip_edges()

		if key.is_empty():
			continue

		if _sound_library.has(key):
			push_warning("Duplicate sound effect: " + key)

		_sound_library[key] = effect


func play_sfx(event_name: String) -> void:

	if not _sound_library.has(event_name):

		if not _missing_sounds.has(event_name):
			push_warning("AudioManager: Missing SFX: " + event_name)
			_missing_sounds[event_name] = true

		return

	var effect: GameSoundEffect = _sound_library[event_name]

	if effect.stream == null:
		return

	# Prevent excessive repetition.
	var now: int = Time.get_ticks_msec()

	var last: int = int(
		_last_played.get(event_name, -1000000)
	)

	if now - last < effect.cooldown * 1000.0:
		return

	# Limit simultaneous sound effects.
	if _active_sounds.size() >= max_simultaneous_sounds:
		return

	# Create an independent player for this sound.
	var player := AudioStreamPlayer.new()

	player.stream = effect.stream
	player.volume_db = effect.volume_db

	player.pitch_scale = maxf(
		0.1,
		effect.pitch_scale + randf_range(
			-effect.pitch_variation,
			effect.pitch_variation
		)
	)

	player.bus = sfx_bus

	add_child(player)

	_active_sounds.append(player)

	_last_played[event_name] = now

	player.finished.connect(
		_on_sfx_finished.bind(player)
	)

	player.play()


func _on_sfx_finished(player: AudioStreamPlayer) -> void:

	_active_sounds.erase(player)

	if is_instance_valid(player):
		player.queue_free()


func stop_all_sfx() -> void:

	for player in _active_sounds:

		if is_instance_valid(player):
			player.stop()
			player.queue_free()

	_active_sounds.clear()
	_last_played.clear()


func has_sfx(event_name: String) -> bool:

	if not _sound_library.has(event_name):
		return false

	var effect: GameSoundEffect = _sound_library[event_name]

	return effect.stream != null


# ============================================================
# MUSIC CONTROL
# ============================================================

func fade_music(
	target_db: float,
	duration: float = 3.0
) -> void:

	if music_player.stream == null:
		push_warning(
			"AudioManager: No music assigned to MusicPlayer."
		)
		return

	_cancel_music_fade()

	target_db = clampf(target_db, SILENT_DB, 0.0)

	if not music_player.playing:

		if target_db <= SILENT_DB:
			return

		music_player.volume_db = SILENT_DB
		music_player.play()

	if duration <= 0.0:

		music_player.volume_db = target_db
		return

	var start_gain: float = db_to_linear(
		music_player.volume_db
	)

	var target_gain: float = db_to_linear(target_db)

	_music_tween = create_tween().set_trans(
		Tween.TRANS_SINE
	).set_ease(
		Tween.EASE_IN_OUT
	)

	_music_tween.tween_method(
		_set_music_gain,
		start_gain,
		target_gain,
		duration
	)


func fade_music_in(duration: float = -1.0) -> void:

	fade_music(
		normal_music_volume_db,
		default_fade_duration if duration < 0.0 else duration
	)


func fade_music_out(duration: float = -1.0) -> void:

	fade_music(
		SILENT_DB,
		default_fade_duration if duration < 0.0 else duration
	)


func stop_music() -> void:

	_cancel_music_fade()

	music_player.stop()
	music_player.volume_db = SILENT_DB


func _set_music_gain(gain: float) -> void:

	music_player.volume_db = linear_to_db(
		maxf(gain, 0.0001)
	)


func _cancel_music_fade() -> void:

	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()

	_music_tween = null
