
extends Node3D

signal flight_finished

# ==========================================
# CAMERA
# ==========================================

@export_group("Camera")
@export var camera: Camera3D

# ==========================================
# FLIGHT SETTINGS
# ==========================================

@export_group("Flight")

@export var target_screen_position := Vector2(0.84, 0.76)
@export var target_depth: float = 9.0

@export var flight_speed: float = 3.5
@export var depth_speed: float = 3.0

@export var minimum_depth: float = 2.0
@export var maximum_depth: float = 30.0

# ==========================================
# HOVER SETTINGS
# ==========================================

@export_group("Hover")

@export var hover_amplitude: float = 0.06
@export var hover_frequency: float = 0.65

@export var drift_amplitude: float = 0.04
@export var drift_frequency: float = 0.25

@export var depth_amplitude: float = 0.025
@export var hover_intensity: float = 1.0

# ==========================================
# TILT SETTINGS
# ==========================================

@export_group("Body Tilt")

@export var idle_tilt: float = 1.5
@export var maximum_tilt: float = 12.0
@export var velocity_tilt: float = 35.0
@export var tilt_smoothing: float = 5.0

# ==========================================
# TEST CONTROLS
# ==========================================

@export_group("Debug")

@export var enable_test_controls: bool = true

# ==========================================
# INTERNAL VARIABLES
# ==========================================

var current_screen_position: Vector2
var smoothed_target: Vector2

var current_depth: float
var smoothed_depth: float

var rest_rotation: Vector3
var elapsed_time: float = 0.0

var current_hover_intensity: float = 1.0
var is_flying: bool = false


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

	update_position()


func _process(delta: float) -> void:

	if delta <= 0.0:
		return

	elapsed_time += delta

	var previous_position: Vector2 = \
		current_screen_position

	current_hover_intensity = lerpf(
		current_hover_intensity,
		hover_intensity,
		1.0 - exp(-4.0 * delta)
	)

	update_flight(delta)
	update_position()

	var screen_velocity: Vector2 = (
		current_screen_position
		- previous_position
	) / delta

	update_tilt(screen_velocity, delta)
	check_flight_finished()


# ==========================================
# FLIGHT MOVEMENT
# ==========================================

func update_flight(delta: float) -> void:

	var flight_weight: float = (
		1.0 - exp(-flight_speed * delta)
	)

	var depth_weight: float = (
		1.0 - exp(-depth_speed * delta)
	)

	# Smooth acceleration.
	smoothed_target = smoothed_target.lerp(
		target_screen_position,
		flight_weight
	)

	# Smooth deceleration.
	current_screen_position = \
		current_screen_position.lerp(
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


# ==========================================
# PROCEDURAL HOVERING
# ==========================================

func update_position() -> void:

	var viewport_size: Vector2 = \
		camera.get_viewport().get_visible_rect().size

	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	var screen_point: Vector2 = (
		current_screen_position * viewport_size
	)

	# Primary vertical hovering.
	var vertical: float = (
		sin(elapsed_time * TAU * hover_frequency)
		* hover_amplitude
	)

	# Secondary wave prevents repetitive motion.
	vertical += (
		sin(
			elapsed_time * TAU
			* hover_frequency * 1.73
		)
		* hover_amplitude * 0.2
	)

	# Gentle sideways drifting.
	var horizontal: float = (
		sin(elapsed_time * TAU * drift_frequency)
		* drift_amplitude
	)

	# Slight forward and backward drifting.
	var depth_offset: float = (
		sin(elapsed_time * 0.8)
		* depth_amplitude
		* current_hover_intensity
	)

	var depth: float = limit_depth(
		current_depth + depth_offset
	)

	# Convert screen coordinates into 3D space.
	var world_target: Vector3 = \
		camera.project_position(
			screen_point,
			depth
		)

	var camera_basis: Basis = \
		camera.global_transform.basis.orthonormalized()

	var hover_offset: Vector3 = (
		camera_basis.x * horizontal
		+ camera_basis.y * vertical
	) * current_hover_intensity

	global_position = world_target + hover_offset


# ==========================================
# BODY TILTING
# ==========================================

func update_tilt(
	screen_velocity: Vector2,
	delta: float
) -> void:

	# Lean into sideways movement.
	var movement_roll: float = clampf(
		-screen_velocity.x * velocity_tilt,
		-maximum_tilt,
		maximum_tilt
	)

	var idle_roll: float = (
		sin(elapsed_time * 1.1)
		* idle_tilt
		* current_hover_intensity
	)

	var desired_roll: float = (
		rest_rotation.z
		+ movement_roll
		+ idle_roll
	)

	rotation_degrees.z = lerpf(
		rotation_degrees.z,
		desired_roll,
		1.0 - exp(-tilt_smoothing * delta)
	)


# ==========================================
# FLIGHT COMPLETION
# ==========================================

func check_flight_finished() -> void:

	if not is_flying:
		return

	var position_error: float = \
		current_screen_position.distance_to(
			target_screen_position
		)

	var depth_error: float = absf(
		current_depth - limit_depth(target_depth)
	)

	if position_error < 0.002 and depth_error < 0.02:
		is_flying = false
		flight_finished.emit()


func limit_depth(value: float) -> float:

	var near_limit: float = maxf(
		minimum_depth,
		camera.near + 0.1
	)

	var far_limit: float = maxf(
		near_limit,
		minf(maximum_depth, camera.far - 0.1)
	)

	return clampf(value, near_limit, far_limit)


# ==========================================
# PUBLIC MOVEMENT COMMANDS
# ==========================================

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


# ==========================================
# TEMPORARY KEYBOARD TESTING
# ==========================================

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
