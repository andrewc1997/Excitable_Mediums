class_name RobotHeadInertia
extends Marker3D

# ============================================================
# HEAD INERTIA
# ============================================================

@export_group("Head Inertia")

@export var enabled: bool = true

@export var tilt_strength: float = 100.0
@export var maximum_tilt: float = 15.0
@export var rotation_smoothing: float = 8.0

# ============================================================
# MOUSE TRACKING
# ============================================================

@export_group("Mouse Tracking")

@export var mouse_tracking_enabled: bool = true

@export var tracking_strength: float = 1.0
@export var tracking_speed: float = 4.5

@export var maximum_yaw: float = 35.0
@export var maximum_pitch: float = 22.0

@export var tracking_distance: float = 0.35
@export var head_center_height: float = 0.25

@export var mouse_deadzone: float = 0.01

@export var invert_horizontal: bool = false
@export var invert_vertical: bool = false

# ============================================================
# TEMPORARY FOCUS
# ============================================================

@export_group("Temporary Focus")

@export var focus_tracking_speed: float = 7.0
@export var focus_tracking_distance: float = 0.10

@export var focus_maximum_yaw: float = 40.0
@export var focus_maximum_pitch: float = 50.0

@export_range(0.0, 1.0, 0.01)
var focus_inertia_suppression: float = 0.8

# ============================================================
# EMOTIONAL MOVEMENT
# ============================================================

@export_group("Emotional Movement")

@export_subgroup("Excited")

@export var excited_tracking_multiplier: float = 1.6

@export var excited_glance_yaw: float = 8.0
@export var excited_glance_pitch: float = 5.0

@export var excited_glance_interval := Vector2(0.35, 0.95)
@export var excited_glance_smoothing: float = 8.0

@export_subgroup("Angry")

@export var angry_tracking_multiplier: float = 0.8

# ============================================================
# REFERENCES
# ============================================================

@export_group("References")

@export var secondary_motion: Node
@export var neck_ik: SkeletonIK3D
@export var camera: Camera3D
@export var robot_container: SubViewportContainer

# ============================================================
# INTERNAL STATE
# ============================================================

var skeleton: Skeleton3D

var rest_basis: Basis
var neck_up: Vector3 = Vector3.UP

var current_rotation: Quaternion = Quaternion.IDENTITY
var current_look: Quaternion = Quaternion.IDENTITY

var excited_weight: float = 0.0
var angry_weight: float = 0.0

var focus_target: Node3D
var focus_blend: float = 0.0

var glance_target := Vector2.ZERO
var current_glance := Vector2.ZERO
var glance_timer: float = 0.0


# ============================================================
# INITIALISATION
# ============================================================

func _ready() -> void:
	skeleton = get_parent() as Skeleton3D

	if skeleton == null:
		push_error("Head_Target must be under Skeleton3D.")
		set_process(false)
		return

	if secondary_motion == null:
		secondary_motion = skeleton.get_node_or_null(
			"SecondaryMotion"
		)

	if neck_ik == null:
		neck_ik = skeleton.get_node_or_null(
			"Neck_IK"
		) as SkeletonIK3D

	if neck_ik == null:
		push_error("Neck IK reference missing.")
		set_process(false)
		return

	if camera == null:
		camera = get_viewport().get_camera_3d()

	if robot_container == null:
		robot_container = (
			get_viewport().get_parent()
			as SubViewportContainer
		)

	var tip_id := skeleton.find_bone(neck_ik.tip_bone)
	var root_id := skeleton.find_bone(neck_ik.root_bone)

	if tip_id == -1 or root_id == -1:
		push_error("Neck bones not found.")
		set_process(false)
		return

	var tip_rest := skeleton.get_bone_global_rest(tip_id)
	var root_rest := skeleton.get_bone_global_rest(root_id)

	rest_basis = tip_rest.basis.orthonormalized()

	var neck_direction := (
		tip_rest.origin - root_rest.origin
	)

	if neck_direction.length() > 0.001:
		neck_up = neck_direction.normalized()

	basis = rest_basis

	neck_ik.override_tip_basis = true

	# Run after flight and secondary motion.
	process_priority = 30


# ============================================================
# MAIN UPDATE
# ============================================================

func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	if camera == null:
		camera = get_viewport().get_camera_3d()

	update_inertia(delta)
	update_excited_glance(delta)
	update_mouse_tracking(delta)

	# Reduce physical head wobble while inspecting
	# an object, without disabling inertia completely.
	var effective_inertia := current_rotation.slerp(
		Quaternion.IDENTITY,
		focus_blend * focus_inertia_suppression
	)

	basis = (
		Basis(effective_inertia)
		* Basis(current_look)
		* rest_basis
	).orthonormalized()


# ============================================================
# PHYSICAL HEAD INERTIA
# ============================================================

func update_inertia(delta: float) -> void:
	var desired_rotation := Quaternion.IDENTITY

	if enabled and secondary_motion != null:
		var lag: Vector3 = secondary_motion.get(
			"spring_offset"
		)

		var sideways_lag := (
			lag - neck_up * lag.dot(neck_up)
		)

		var lag_amount := sideways_lag.length()

		if lag_amount > 0.0001:
			var rotation_axis := (
				neck_up.cross(sideways_lag)
			).normalized()

			var angle := deg_to_rad(
				minf(
					lag_amount * tilt_strength,
					maximum_tilt
				)
			)

			desired_rotation = Quaternion(
				rotation_axis,
				angle
			)

	current_rotation = current_rotation.slerp(
		desired_rotation,
		1.0 - exp(-rotation_smoothing * delta)
	).normalized()


# ============================================================
# EXCITED HEAD MOVEMENT
# ============================================================

func update_excited_glance(delta: float) -> void:
	var can_glance := (
		excited_weight > 0.01
		and not is_instance_valid(focus_target)
	)

	if can_glance:
		glance_timer -= delta

		if glance_timer <= 0.0:
			glance_target = Vector2(
				randf_range(
					-excited_glance_yaw,
					excited_glance_yaw
				),
				randf_range(
					-excited_glance_pitch,
					excited_glance_pitch
				)
			)

			glance_timer = randf_range(
				maxf(excited_glance_interval.x, 0.1),
				maxf(
					excited_glance_interval.y,
					maxf(excited_glance_interval.x, 0.1)
				)
			)
	else:
		glance_target = Vector2.ZERO
		glance_timer = 0.0

	current_glance = current_glance.lerp(
		glance_target,
		1.0 - exp(
			-maxf(excited_glance_smoothing, 0.1) * delta
		)
	)


# ============================================================
# LOOKING AND TRACKING
# ============================================================

func update_mouse_tracking(delta: float) -> void:
	var desired_look := Quaternion.IDENTITY

	var speed_multiplier := (
		1.0
		+ (excited_tracking_multiplier - 1.0) * excited_weight
		+ (angry_tracking_multiplier - 1.0) * angry_weight
	)

	var speed := tracking_speed * speed_multiplier

	var has_focus := is_instance_valid(focus_target)

	focus_blend = lerpf(
		focus_blend,
		1.0 if has_focus else 0.0,
		1.0 - exp(-focus_tracking_speed * delta)
	)

	if camera != null:
		if has_focus:
			# Temporary focus overrides mouse tracking
			# and excited head movements.
			desired_look = calculate_focus_rotation()
			speed = focus_tracking_speed

		else:
			if mouse_tracking_enabled:
				desired_look = calculate_mouse_rotation()

			var glance := rotation_from_angles(
				deg_to_rad(current_glance.x * excited_weight),
				deg_to_rad(current_glance.y * excited_weight)
			)

			desired_look = (
				desired_look * glance
			).normalized()

	current_look = current_look.slerp(
		desired_look,
		1.0 - exp(-maxf(speed, 0.1) * delta)
	).normalized()


func get_head_center() -> Vector3:
	return (
		global_position
		+ skeleton.global_transform.basis
		* neck_up
		* head_center_height
	)


# ============================================================
# MOUSE LOOK
# ============================================================

func calculate_mouse_rotation() -> Quaternion:
	var viewport_size := (
		camera.get_viewport().get_visible_rect().size
	)

	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Quaternion.IDENTITY

	var mouse_position := get_robot_mouse_position(
		viewport_size
	)

	if not Rect2(
		Vector2.ZERO,
		viewport_size
	).has_point(mouse_position):
		return Quaternion.IDENTITY

	var head_center := get_head_center()

	if camera.is_position_behind(head_center):
		return Quaternion.IDENTITY

	var head_screen_position := camera.unproject_position(
		head_center
	)

	var difference := (
		mouse_position - head_screen_position
	) / viewport_size.y

	if difference.length() < mouse_deadzone:
		return Quaternion.IDENTITY

	return calculate_look_rotation(
		difference,
		tracking_distance,
		tracking_strength,
		maximum_yaw,
		maximum_pitch
	)


# ============================================================
# TEMPORARY FOCUS LOOK
# ============================================================

func calculate_focus_rotation() -> Quaternion:
	if not is_instance_valid(focus_target):
		return Quaternion.IDENTITY

	var viewport_size := (
		camera.get_viewport().get_visible_rect().size
	)

	if viewport_size.y <= 0.0:
		return Quaternion.IDENTITY

	var head_center := get_head_center()
	var focus_position := focus_target.global_position

	if (
		camera.is_position_behind(head_center)
		or camera.is_position_behind(focus_position)
	):
		return Quaternion.IDENTITY

	var head_screen_position := camera.unproject_position(
		head_center
	)

	var focus_screen_position := camera.unproject_position(
		focus_position
	)

	var difference := (
		focus_screen_position - head_screen_position
	) / viewport_size.y

	return calculate_look_rotation(
		difference,
		focus_tracking_distance,
		1.0,
		focus_maximum_yaw,
		focus_maximum_pitch
	)


# ============================================================
# SHARED LOOK CALCULATION
# ============================================================

func calculate_look_rotation(
	difference: Vector2,
	distance: float,
	strength: float,
	yaw_limit: float,
	pitch_limit: float
) -> Quaternion:
	var response_distance := maxf(distance, 0.001)

	var yaw := (
		atan2(difference.x, response_distance)
		* strength
	)

	var pitch := (
		atan2(difference.y, response_distance)
		* strength
	)

	if invert_horizontal:
		yaw = -yaw

	if invert_vertical:
		pitch = -pitch

	yaw = clampf(
		yaw,
		-deg_to_rad(yaw_limit),
		deg_to_rad(yaw_limit)
	)

	pitch = clampf(
		pitch,
		-deg_to_rad(pitch_limit),
		deg_to_rad(pitch_limit)
	)

	return rotation_from_angles(yaw, pitch)


func rotation_from_angles(
	yaw: float,
	pitch: float
) -> Quaternion:
	if camera == null:
		return Quaternion.IDENTITY

	var camera_basis := (
		camera.global_transform.basis.orthonormalized()
	)

	var inverse_skeleton := (
		skeleton.global_transform.basis.inverse()
	)

	var right_axis := (
		inverse_skeleton * camera_basis.x
	).normalized()

	var up_axis := (
		inverse_skeleton * camera_basis.y
	).normalized()

	var yaw_rotation := Quaternion(up_axis, yaw)
	var pitch_rotation := Quaternion(right_axis, pitch)

	return (
		yaw_rotation * pitch_rotation
	).normalized()


# ============================================================
# SUBVIEWPORT MOUSE POSITION
# ============================================================

func get_robot_mouse_position(
	viewport_size: Vector2
) -> Vector2:
	if robot_container != null:
		var container_size := robot_container.size

		if container_size.x > 0.0 and container_size.y > 0.0:
			var local_mouse := (
				robot_container.get_local_mouse_position()
			)

			return (
				local_mouse / container_size
			) * viewport_size

	return camera.get_viewport().get_mouse_position()


# ============================================================
# EMOTION CONTROLS
# ============================================================

func set_emotion_weights(
	excited: float,
	angry: float
) -> void:
	excited_weight = clampf(excited, 0.0, 1.0)
	angry_weight = clampf(angry, 0.0, 1.0)


# ============================================================
# PUBLIC FOCUS CONTROLS
# ============================================================

func set_focus_target(target: Node3D) -> void:
	focus_target = target


func clear_focus_target(target: Node3D = null) -> void:
	# Only clear the requested focus if it still owns
	# the head's attention.
	if target == null or focus_target == target:
		focus_target = null


func is_focusing() -> bool:
	return is_instance_valid(focus_target)


# ============================================================
# EXISTING PUBLIC CONTROLS
# ============================================================

func set_mouse_tracking(value: bool) -> void:
	mouse_tracking_enabled = value


func set_tracking_strength(value: float) -> void:
	tracking_strength = clampf(value, 0.0, 3.0)


func set_head_inertia(value: bool) -> void:
	enabled = value
