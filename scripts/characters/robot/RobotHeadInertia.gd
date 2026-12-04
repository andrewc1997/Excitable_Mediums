
extends Marker3D

# ==========================================
# HEAD INERTIA
# ==========================================

@export_group("Head Inertia")

@export var enabled: bool = true

@export var tilt_strength: float = 100.0
@export var maximum_tilt: float = 15.0
@export var rotation_smoothing: float = 8.0

# ==========================================
# MOUSE TRACKING
# ==========================================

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

# ==========================================
# REFERENCES
# ==========================================

@export_group("References")

@export var secondary_motion: Node
@export var neck_ik: SkeletonIK3D
@export var camera: Camera3D
@export var robot_container: SubViewportContainer

# ==========================================
# INTERNAL VARIABLES
# ==========================================

var skeleton: Skeleton3D

var rest_basis: Basis
var neck_up: Vector3 = Vector3.UP

var current_rotation: Quaternion = Quaternion.IDENTITY
var current_look: Quaternion = Quaternion.IDENTITY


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

	var tip_id: int = skeleton.find_bone(
		neck_ik.tip_bone
	)

	var root_id: int = skeleton.find_bone(
		neck_ik.root_bone
	)

	if tip_id == -1 or root_id == -1:
		push_error("Neck bones not found.")
		set_process(false)
		return

	var tip_rest: Transform3D = \
		skeleton.get_bone_global_rest(tip_id)

	var root_rest: Transform3D = \
		skeleton.get_bone_global_rest(root_id)

	# Preserve the original head orientation.
	rest_basis = tip_rest.basis.orthonormalized()

	var neck_direction: Vector3 = (
		tip_rest.origin - root_rest.origin
	)

	if neck_direction.length() > 0.001:
		neck_up = neck_direction.normalized()

	basis = rest_basis

	neck_ik.override_tip_basis = true

	# Run after flight and secondary motion.
	process_priority = 30


func _process(delta: float) -> void:

	if delta <= 0.0:
		return

	if camera == null:
		camera = get_viewport().get_camera_3d()

	update_inertia(delta)
	update_mouse_tracking(delta)

	# Combine mouse tracking with physical inertia.
	basis = (
		Basis(current_rotation)
		* Basis(current_look)
		* rest_basis
	).orthonormalized()


# ==========================================
# EXISTING HEAD INERTIA
# ==========================================

func update_inertia(delta: float) -> void:

	var desired_rotation := Quaternion.IDENTITY

	if enabled and secondary_motion != null:

		var lag: Vector3 = secondary_motion.get(
			"spring_offset"
		)

		var sideways_lag: Vector3 = (
			lag - neck_up * lag.dot(neck_up)
		)

		var lag_amount: float = sideways_lag.length()

		if lag_amount > 0.0001:

			var rotation_axis: Vector3 = (
				neck_up.cross(sideways_lag)
			).normalized()

			var angle: float = deg_to_rad(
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


# ==========================================
# MOUSE TRACKING
# ==========================================

func update_mouse_tracking(delta: float) -> void:

	var desired_look := Quaternion.IDENTITY

	if mouse_tracking_enabled and camera != null:
		desired_look = calculate_mouse_rotation()

	current_look = current_look.slerp(
		desired_look,
		1.0 - exp(-tracking_speed * delta)
	).normalized()


func calculate_mouse_rotation() -> Quaternion:

	var viewport_size: Vector2 = (
		camera.get_viewport().get_visible_rect().size
	)

	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return Quaternion.IDENTITY

	var mouse_position: Vector2 = get_robot_mouse_position(
		viewport_size
	)

	# Return to neutral if the mouse leaves the game.
	if not Rect2(
		Vector2.ZERO,
		viewport_size
	).has_point(mouse_position):

		return Quaternion.IDENTITY

	# Estimate the centre of the computer screen
	# rather than tracking from the neck joint.
	var head_center: Vector3 = (
		global_position
		+ skeleton.global_transform.basis
		* neck_up
		* head_center_height
	)

	if camera.is_position_behind(head_center):
		return Quaternion.IDENTITY

	# Find where the robot's head appears on screen.
	var head_screen_position: Vector2 = (
		camera.unproject_position(head_center)
	)

	var difference: Vector2 = (
		mouse_position - head_screen_position
	)

	# Normalise against screen height.
	# This keeps tracking consistent across resolutions.
	difference /= viewport_size.y

	if difference.length() < mouse_deadzone:
		return Quaternion.IDENTITY

	var response_distance: float = maxf(
		tracking_distance,
		0.001
	)

	# Calculate horizontal and vertical angles.
	var yaw: float = atan2(
		difference.x,
		response_distance
	)

	var pitch: float = atan2(
		difference.y,
		response_distance
	)

	yaw *= tracking_strength
	pitch *= tracking_strength

	if invert_horizontal:
		yaw = -yaw

	if invert_vertical:
		pitch = -pitch

	# Prevent unnatural twisting.
	yaw = clampf(
		yaw,
		-deg_to_rad(maximum_yaw),
		deg_to_rad(maximum_yaw)
	)

	pitch = clampf(
		pitch,
		-deg_to_rad(maximum_pitch),
		deg_to_rad(maximum_pitch)
	)

	# Convert the camera axes into skeleton space.
	var camera_basis: Basis = (
		camera.global_transform.basis.orthonormalized()
	)

	var inverse_skeleton: Basis = (
		skeleton.global_transform.basis.inverse()
	)

	var right_axis: Vector3 = (
		inverse_skeleton * camera_basis.x
	).normalized()

	var up_axis: Vector3 = (
		inverse_skeleton * camera_basis.y
	).normalized()

	var yaw_rotation := Quaternion(
		up_axis,
		yaw
	)

	var pitch_rotation := Quaternion(
		right_axis,
		pitch
	)

	return (
		yaw_rotation * pitch_rotation
	).normalized()


# ==========================================
# SUBVIEWPORT MOUSE POSITION
# ==========================================

func get_robot_mouse_position(
	viewport_size: Vector2
) -> Vector2:

	if robot_container != null:

		var container_size: Vector2 = (
			robot_container.size
		)

		if container_size.x > 0.0 and container_size.y > 0.0:

			var local_mouse: Vector2 = (
				robot_container.get_local_mouse_position()
			)

			return (
				local_mouse / container_size
			) * viewport_size

	# Fallback for the standalone 3D test scene.
	return camera.get_viewport().get_mouse_position()


# ==========================================
# PUBLIC CONTROLS
# ==========================================

func set_mouse_tracking(value: bool) -> void:

	mouse_tracking_enabled = value


func set_tracking_strength(value: float) -> void:

	tracking_strength = clampf(value, 0.0, 3.0)


func set_head_inertia(value: bool) -> void:

	enabled = value
