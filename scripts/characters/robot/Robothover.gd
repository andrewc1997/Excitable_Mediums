class_name RobotHover
extends Node3D

signal flight_finished

# ============================================================
# CAMERA
# ============================================================

@export_group("Camera")
@export var camera: Camera3D

# ============================================================
# FLIGHT
# ============================================================

@export_group("Flight")

@export var target_screen_position := Vector2(0.84, 0.76)
@export var target_depth: float = 9.0

@export var flight_speed: float = 3.5
@export var depth_speed: float = 3.0

@export var minimum_depth: float = 2.0
@export var maximum_depth: float = 30.0

# ============================================================
# HOVER
# ============================================================

@export_group("Hover")

@export var hover_amplitude: float = 0.06
@export var hover_frequency: float = 0.65

@export var drift_amplitude: float = 0.04
@export var drift_frequency: float = 0.25

@export var depth_amplitude: float = 0.025
@export var hover_intensity: float = 1.0

# ============================================================
# BODY TILT
# ============================================================

@export_group("Body Tilt")

@export var idle_tilt: float = 1.5
@export var maximum_tilt: float = 12.0
@export var velocity_tilt: float = 35.0
@export var tilt_smoothing: float = 5.0

# ============================================================
# EXCITED PERSONALITY
# ============================================================

@export_group("Excited Personality")

@export var excited_flight_multiplier: float = 1.4
@export var excited_hover_multiplier: float = 1.8
@export var excited_frequency_multiplier: float = 1.5
@export var excited_tilt_multiplier: float = 2.0
@export var excited_pitch_strength: float = 0.65

@export_subgroup("Idle Roaming")

@export var allow_idle_roaming: bool = true

# Normalised screen distances.
@export var excited_roam_radius := Vector2(0.045, 0.035)

@export var excited_roam_interval := Vector2(0.7, 1.5)
@export var excited_roam_speed: float = 3.2

# ============================================================
# ANGRY PERSONALITY
# ============================================================

@export_group("Angry Personality")

@export var angry_flight_multiplier: float = 0.65
@export var angry_hover_multiplier: float = 0.4
@export var angry_frequency_multiplier: float = 0.7
@export var angry_tilt_multiplier: float = 1.5
@export var angry_pitch_strength: float = 0.3

# ============================================================
# DEBUG
# ============================================================

@export_group("Debug")
@export var enable_test_controls: bool = true

# ============================================================
# INTERNAL STATE
# ============================================================

var current_screen_position: Vector2
var smoothed_target: Vector2

var current_depth: float
var smoothed_depth: float

var rest_rotation: Vector3
var elapsed_time: float = 0.0

var hover_phase: float = 0.0
var drift_phase: float = 0.0
var depth_phase: float = 0.0

var current_hover_intensity: float = 1.0
var is_flying: bool = false

var excited_weight: float = 0.0
var angry_weight: float = 0.0

var roam_offset := Vector2.ZERO
var roam_goal := Vector2.ZERO
var roam_timer: float = 0.0
var roam_velocity := Vector2.ZERO


# ============================================================
# INITIALISATION
# ============================================================

func _ready() -> void:
	if camera == null:
		camera = get_viewport().get_camera_3d()

	if camera == null:
		push_warning("RobotHover: No camera found.")
		set_process(false)
		set_process_input(false)
		return

	current_screen_position = target_screen_position
	smoothed_target = target_screen_position

	current_depth = limit_depth(target_depth)
	smoothed_depth = current_depth

	rest_rotation = rotation_degrees
	current_hover_intensity = hover_intensity

	process_priority = 0

	update_position()


# ============================================================
# MAIN UPDATE
# ============================================================

func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	elapsed_time += delta

	var previous_position := (
		current_screen_position + roam_offset
	)

	var frequency_multiplier := mood_multiplier(
		excited_frequency_multiplier,
		angry_frequency_multiplier
	)

	# Continuous phases prevent sudden jumps when
	# changing the hovering frequency.
	hover_phase += (
		delta * TAU * hover_frequency
		* frequency_multiplier
	)

	drift_phase += (
		delta * TAU * drift_frequency
		* frequency_multiplier
	)

	depth_phase += (
		delta * 0.8 * frequency_multiplier
	)

	var desired_intensity := (
		hover_intensity
		* mood_multiplier(
			excited_hover_multiplier,
			angry_hover_multiplier
		)
	)

	current_hover_intensity = lerpf(
		current_hover_intensity,
		desired_intensity,
		1.0 - exp(-4.0 * delta)
	)

	update_flight(delta)
	update_idle_roaming(delta)
	update_position()

	var screen_velocity := (
		current_screen_position
		+ roam_offset
		- previous_position
	) / delta

	update_tilt(screen_velocity, delta)
	check_flight_finished()


# ============================================================
# FLIGHT MOVEMENT
# ============================================================

func update_flight(delta: float) -> void:
	var speed_multiplier := mood_multiplier(
		excited_flight_multiplier,
		angry_flight_multiplier
	)

	var flight_weight := (
		1.0 - exp(-flight_speed * speed_multiplier * delta)
	)

	var depth_weight := (
		1.0 - exp(-depth_speed * speed_multiplier * delta)
	)

	smoothed_target = smoothed_target.lerp(
		target_screen_position,
		flight_weight
	)

	current_screen_position = current_screen_position.lerp(
		smoothed_target,
		flight_weight
	)

	smoothed_depth = lerpf(
		smoothed_depth,
		limit_depth(target_depth),
		depth_weight
	)

	current_depth = lerpf(
		current_depth,
		smoothed_depth,
		depth_weight
	)


# ============================================================
# EXCITED IDLE ROAMING
# ============================================================

func update_idle_roaming(delta: float) -> void:
	var safe_screen := Rect2(
		Vector2(0.05, 0.05),
		Vector2(0.90, 0.90)
	)

	var can_roam := (
		allow_idle_roaming
		and excited_weight > 0.01
		and not is_flying
		and safe_screen.has_point(target_screen_position)
	)

	if can_roam:
		roam_timer -= delta

		if roam_timer <= 0.0:
			roam_goal = Vector2(
				randf_range(
					-excited_roam_radius.x,
					excited_roam_radius.x
				),
				randf_range(
					-excited_roam_radius.y,
					excited_roam_radius.y
				)
			)

			var destination := (
				target_screen_position + roam_goal
			)

			destination.x = clampf(destination.x, 0.05, 0.95)
			destination.y = clampf(destination.y, 0.05, 0.95)

			roam_goal = destination - target_screen_position

			var minimum := maxf(excited_roam_interval.x, 0.1)
			var maximum := maxf(excited_roam_interval.y, minimum)

			roam_timer = randf_range(minimum, maximum)

	else:
		roam_goal = Vector2.ZERO
		roam_timer = 0.0

	# Preserve velocity when changing destinations.
	var desired_offset := roam_goal * excited_weight

	var stiffness := maxf(excited_roam_speed, 0.1)

	var displacement := roam_offset - desired_offset

	var movement := (
		roam_velocity
		+ displacement * stiffness
	)

	var decay := exp(-stiffness * delta)

	roam_offset = (
		desired_offset
		+ (displacement + movement * delta) * decay
	)

	roam_velocity = (
		roam_velocity
		- movement * stiffness * delta
	) * decay







# ============================================================
# PROCEDURAL HOVERING
# ============================================================

func update_position() -> void:
	var viewport_size := camera.get_viewport().get_visible_rect().size

	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	var screen_point := (
		(current_screen_position + roam_offset)
		* viewport_size
	)

	var vertical := (
		sin(hover_phase) * hover_amplitude
		+ sin(hover_phase * 1.73) * hover_amplitude * 0.2
	)

	var horizontal := sin(drift_phase) * drift_amplitude

	var depth_offset := (
		sin(depth_phase)
		* depth_amplitude
		* current_hover_intensity
	)

	var depth := limit_depth(
		current_depth + depth_offset
	)

	var world_target := camera.project_position(
		screen_point,
		depth
	)

	var camera_basis := (
		camera.global_transform.basis.orthonormalized()
	)

	var hover_offset := (
		camera_basis.x * horizontal
		+ camera_basis.y * vertical
	) * current_hover_intensity

	global_position = world_target + hover_offset


# ============================================================
# BODY TILTING
# ============================================================

func update_tilt(
	screen_velocity: Vector2,
	delta: float
) -> void:
	var tilt_multiplier := mood_multiplier(
		excited_tilt_multiplier,
		angry_tilt_multiplier
	)

	var tilt_limit := maximum_tilt * tilt_multiplier
	var tilt_response := velocity_tilt * tilt_multiplier

	# Bank into horizontal movement.
	var movement_roll := clampf(
		-screen_velocity.x * tilt_response,
		-tilt_limit,
		tilt_limit
	)

	var idle_roll := (
		sin(elapsed_time * 1.1)
		* idle_tilt
		* current_hover_intensity
	)

	var desired_roll := (
		rest_rotation.z
		+ movement_roll
		+ idle_roll
	)

	# Additional vertical pitch for emotional movement.
	# Normal mode retains the original resting pitch.
	var pitch_strength := (
		excited_pitch_strength * excited_weight
		+ angry_pitch_strength * angry_weight
	)

	var movement_pitch := clampf(
		screen_velocity.y * tilt_response * pitch_strength,
		-tilt_limit,
		tilt_limit
	)

	var desired_pitch := rest_rotation.x + movement_pitch

	var weight := 1.0 - exp(-tilt_smoothing * delta)

	rotation_degrees.z = lerpf(
		rotation_degrees.z,
		desired_roll,
		weight
	)

	rotation_degrees.x = lerpf(
		rotation_degrees.x,
		desired_pitch,
		weight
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


func mood_multiplier(
	excited_value: float,
	angry_value: float
) -> float:
	return (
		1.0
		+ (excited_value - 1.0) * excited_weight
		+ (angry_value - 1.0) * angry_weight
	)


func set_idle_roaming(value: bool) -> void:
	allow_idle_roaming = value


# ============================================================
# FLIGHT COMPLETION
# ============================================================

func check_flight_finished() -> void:
	if not is_flying:
		return

	var position_error := current_screen_position.distance_to(
		target_screen_position
	)

	var depth_error := absf(
		current_depth - limit_depth(target_depth)
	)

	if position_error < 0.002 and depth_error < 0.02:
		is_flying = false
		flight_finished.emit()


func limit_depth(value: float) -> float:
	var near_limit := maxf(
		minimum_depth,
		camera.near + 0.1
	)

	var far_limit := maxf(
		near_limit,
		minf(maximum_depth, camera.far - 0.1)
	)

	return clampf(value, near_limit, far_limit)


# ============================================================
# PUBLIC MOVEMENT COMMANDS
# ============================================================

func fly_to(
	screen_position: Vector2,
	depth: float = 9.0
) -> void:
	target_screen_position = screen_position
	target_depth = depth
	is_flying = true


func return_to_corner() -> void:
	fly_to(Vector2(0.84, 0.76), 9.0)


func move_to_centre() -> void:
	fly_to(Vector2(0.5, 0.5), 7.0)


func approach_player() -> void:
	fly_to(Vector2(0.5, 0.5), 4.0)


func move_away() -> void:
	fly_to(Vector2(0.5, 0.5), 14.0)


func peek_left() -> void:
	fly_to(Vector2(-0.05, 0.45), 7.0)


func peek_right() -> void:
	fly_to(Vector2(1.05, 0.45), 7.0)


func peek_above() -> void:
	fly_to(Vector2(0.5, -0.05), 7.0)


func leave_screen() -> void:
	fly_to(Vector2(1.5, 0.5), 9.0)


func set_hover_intensity(value: float) -> void:
	hover_intensity = clampf(value, 0.0, 3.0)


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
			KEY_1:
				return_to_corner()
			KEY_2:
				move_to_centre()
			KEY_3:
				approach_player()
			KEY_4:
				move_away()
			KEY_5:
				peek_left()
			KEY_6:
				peek_right()
			KEY_7:
				peek_above()
			KEY_8:
				leave_screen()
