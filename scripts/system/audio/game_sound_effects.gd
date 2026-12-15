extends Resource
class_name GameSoundEffect

@export var event_name: String = ""
@export var stream: AudioStream

@export_group("Playback")

@export_range(-80.0, 0.0, 0.5)
var volume_db: float = -12.0

@export_range(0.5, 2.0, 0.01)
var pitch_scale: float = 1.0

@export_range(0.0, 0.5, 0.01)
var pitch_variation: float = 0.05

@export_range(0.0, 2.0, 0.01)
var cooldown: float = 0.08
