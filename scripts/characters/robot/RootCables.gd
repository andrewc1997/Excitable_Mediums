
extends Node3D

# ==========================================
# CABLE APPEARANCE
# ==========================================

@export_group("Cable Appearance")

@export var cable_1_color: Color = Color(0.65, 0.06, 0.04)
@export var cable_2_color: Color = Color(0.04, 0.25, 0.65)
@export var cable_3_color: Color = Color(0.04, 0.45, 0.12)

@export_range(0.005, 0.15, 0.001)
var cable_radius: float = 0.025

@export_range(8, 64, 1)
var cable_segments: int = 32

@export_range(4, 16, 1)
var radial_segments: int = 8

@export var metallic: float = 0.0
@export var roughness: float = 0.65

# ==========================================
# CABLE SHAPE
# ==========================================

@export_group("Cable Shape")

@export var sag_strength: float = 0.18
@export var maximum_sag: float = 1.2

@export var socket_lead: float = 0.35
@export var anchor_lead: float = 0.65

@export var follow_socket_rotation: bool = false

# Local direction in which the cable
# exits each socket when enabled.
@export var socket_exit_axis: Vector3 = Vector3(0, 0, -1)

# ==========================================
# MOVEMENT PHYSICS
# ==========================================

@export_group("Cable Physics")

@export var movement_drag: float = 0.12
@export var spring_stiffness: float = 22.0
@export var spring_damping: float = 5.0

@export var maximum_sway: float = 0.8
@export var velocity_smoothing: float = 8.0

@export var idle_sway: float = 0.025
@export var idle_frequency: float = 0.45

# ==========================================
# OPTIONAL AUTOMATIC ANCHOR PLACEMENT
# ==========================================

@export_group("Screen Anchors")

@export var automatic_anchor_position: bool = false
@export var camera: Camera3D

@export var anchor_screen_position := Vector2(0.94, 1.15)
@export var anchor_screen_spacing: float = 0.025
@export var anchor_depth: float = 9.0

# ==========================================
# INTERNAL CABLE DATA
# ==========================================

class CableState:

	var socket: Marker3D
	var anchor: Marker3D

	var mesh_instance: MeshInstance3D
	var cable_mesh: ImmediateMesh
	var material: StandardMaterial3D

	var previous_socket_position: Vector3

	var smoothed_velocity := Vector3.ZERO
	var sway_offset := Vector3.ZERO
	var sway_velocity := Vector3.ZERO

	var phase: float = 0.0
	var initialized: bool = false


var cables: Array[CableState] = []
var elapsed_time: float = 0.0


func _ready() -> void:

	set_process(false)

	# Run after the flight and head controllers.
	process_priority = 100

	# Wait until the robot scene is ready.
	call_deferred("setup_cables")


# ==========================================
# INITIALIZATION
# ==========================================

func setup_cables() -> void:

	var world: Node = get_parent()

	if camera == null:
		camera = get_viewport().get_camera_3d()

	var colors: Array[Color] = [
		cable_1_color,
		cable_2_color,
		cable_3_color
	]

	for i in range(3):

		var socket_name: String = (
			"CableSocket_%d" % (i + 1)
		)

		var anchor_name: String = (
			"CableAnchor_%d" % (i + 1)
		)

		var socket := world.find_child(
			socket_name,
			true,
			false
		) as Marker3D

		var anchor := get_node_or_null(
			anchor_name
		) as Marker3D

		if socket == null:
			push_warning(
				"RobotCables: Missing " + socket_name
			)
			continue

		if anchor == null:
			push_warning(
				"RobotCables: Missing " + anchor_name
			)
			continue

		var cable := CableState.new()

		cable.socket = socket
		cable.anchor = anchor
		cable.phase = float(i) * 2.1

		# Create a unique material for each cable.
		cable.material = StandardMaterial3D.new()

		cable.material.albedo_color = colors[i]
		cable.material.metallic = metallic
		cable.material.roughness = roughness

		# Create the runtime mesh.
		cable.cable_mesh = ImmediateMesh.new()

		cable.mesh_instance = MeshInstance3D.new()
		cable.mesh_instance.name = (
			"GeneratedCable_%d" % (i + 1)
		)

		cable.mesh_instance.mesh = cable.cable_mesh

		cable.mesh_instance.cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		add_child(cable.mesh_instance)

		cables.append(cable)

		print(
			"RobotCables: Connected ",
			socket_name,
			" to ",
			anchor_name
		)

	if cables.is_empty():
		push_error("RobotCables: No cables created.")
		return

	update_anchor_positions()

	set_process(true)


# ==========================================
# FRAME UPDATE
# ==========================================

func _process(delta: float) -> void:

	if delta <= 0.0:
		return

	# Defer the mesh update until after normal
	# movement processing for this frame.
	call_deferred("update_cables", delta)


func update_cables(delta: float) -> void:

	elapsed_time += delta

	update_anchor_positions()

	for cable in cables:

		if not is_instance_valid(cable.socket):
			continue

		if not is_instance_valid(cable.anchor):
			continue

		update_cable_physics(cable, delta)

		var points: PackedVector3Array = \
			calculate_cable_curve(cable)

		rebuild_cable_mesh(cable, points)


# ==========================================
# AUTOMATIC ANCHOR POSITION
# ==========================================

func update_anchor_positions() -> void:

	if not automatic_anchor_position:
		return

	if camera == null:
		return

	var viewport_size: Vector2 = (
		camera.get_viewport().get_visible_rect().size
	)

	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return

	for i in range(3):

		var anchor := get_node_or_null(
			"CableAnchor_%d" % (i + 1)
		) as Marker3D

		if anchor == null:
			continue

		var screen_position := anchor_screen_position

		screen_position.x += (
			float(i - 1) * anchor_screen_spacing
		)

		anchor.global_position = camera.project_position(
			screen_position * viewport_size,
			maxf(anchor_depth, camera.near + 0.1)
		)


# ==========================================
# CABLE INERTIA
# ==========================================

func update_cable_physics(
	cable: CableState,
	delta: float
) -> void:

	var socket_position: Vector3 = (
		cable.socket.global_position
	)

	if not cable.initialized:

		cable.previous_socket_position = socket_position
		cable.initialized = true
		return

	var displacement: Vector3 = (
		socket_position
		- cable.previous_socket_position
	)

	cable.previous_socket_position = socket_position

	# Avoid extreme reactions to teleports
	# or large frame delays.
	if delta > 0.15 or displacement.length() > 3.0:

		cable.smoothed_velocity = Vector3.ZERO
		cable.sway_offset = Vector3.ZERO
		cable.sway_velocity = Vector3.ZERO
		return

	var velocity: Vector3 = displacement / delta

	cable.smoothed_velocity = \
		cable.smoothed_velocity.lerp(
			velocity,
			1.0 - exp(-velocity_smoothing * delta)
		)

	# Cables trail behind the robot's movement.
	var desired_sway: Vector3 = (
		-cable.smoothed_velocity * movement_drag
	)

	desired_sway = desired_sway.limit_length(
		maximum_sway
	)

	# Stable damped spring simulation.
	var remaining: float = minf(delta, 0.1)

	while remaining > 0.0:

		var step: float = minf(
			remaining,
			1.0 / 120.0
		)

		var force: Vector3 = (
			(desired_sway - cable.sway_offset)
			* spring_stiffness
			- cable.sway_velocity * spring_damping
		)

		cable.sway_velocity += force * step
		cable.sway_offset += cable.sway_velocity * step

		remaining -= step

	cable.sway_offset = cable.sway_offset.limit_length(
		maximum_sway
	)


# ==========================================
# PROCEDURAL CABLE CURVE
# ==========================================

func calculate_cable_curve(
	cable: CableState
) -> PackedVector3Array:

	var points := PackedVector3Array()

	var start: Vector3 = cable.socket.global_position
	var finish: Vector3 = cable.anchor.global_position

	var distance: float = start.distance_to(finish)

	if distance < 0.001:
		return points

	var direction: Vector3 = (
		finish - start
	).normalized()

	var exit_direction: Vector3 = direction

	if follow_socket_rotation:

		if socket_exit_axis.length_squared() > 0.0001:

			exit_direction = (
				cable.socket.global_transform.basis
				* socket_exit_axis
			).normalized()

	# Cable sag increases as more cable is released.
	var sag: float = minf(
		distance * sag_strength,
		maximum_sag
	)

	var start_lead: float = minf(
		socket_lead,
		distance * 0.35
	)

	var end_lead: float = minf(
		anchor_lead,
		distance * 0.4
	)

	# Cubic Bezier control points.
	var p0: Vector3 = start

	var p1: Vector3 = (
		start + exit_direction * start_lead
	)

	# The cable approaches the bottom anchor
	# from above.
	var p2: Vector3 = (
		finish + Vector3.UP * end_lead
	)

	var p3: Vector3 = finish

	var segment_count: int = maxi(cable_segments, 2)

	for i in range(segment_count + 1):

		var t: float = (
			float(i) / float(segment_count)
		)

		var u: float = 1.0 - t

		# Cubic Bezier curve.
		var point: Vector3 = (
			p0 * u * u * u
			+ p1 * 3.0 * u * u * t
			+ p2 * 3.0 * u * t * t
			+ p3 * t * t * t
		)

		# Motion is strongest in the middle.
		# Both endpoints remain fixed.
		var envelope: float = sin(t * PI)
		envelope *= envelope

		point += (
			Vector3.DOWN * sag * envelope
		)

		point += (
			cable.sway_offset * envelope
		)

		# A small independent wave in each cable.
		var wave: float = sin(
			elapsed_time * TAU * idle_frequency
			+ cable.phase
			+ t * TAU
		)

		point += (
			Vector3.RIGHT
			* wave
			* idle_sway
			* envelope
		)

		# Convert world position into mesh space.
		points.append(to_local(point))

	return points


# ==========================================
# GENERATE THE CYLINDRICAL MESH
# ==========================================

func rebuild_cable_mesh(
	cable: CableState,
	points: PackedVector3Array
) -> void:

	var immediate: ImmediateMesh = cable.cable_mesh

	immediate.clear_surfaces()

	if points.size() < 2:
		return

	var ring_vertices := PackedVector3Array()
	var ring_normals := PackedVector3Array()

	var sides: int = maxi(radial_segments, 3)

	var previous_normal := Vector3.ZERO

	# Generate a circular ring at every point.
	for i in range(points.size()):

		var tangent: Vector3

		if i == 0:

			tangent = (
				points[1] - points[0]
			).normalized()

		elif i == points.size() - 1:

			tangent = (
				points[i] - points[i - 1]
			).normalized()

		else:

			tangent = (
				points[i + 1] - points[i - 1]
			).normalized()

		if tangent.length_squared() < 0.0001:
			tangent = Vector3.UP

		# Maintain consistent ring orientation
		# along the entire curved cable.
		var normal: Vector3 = (
			previous_normal
			- tangent * previous_normal.dot(tangent)
		)

		if normal.length_squared() < 0.0001:

			normal = tangent.cross(Vector3.UP)

			if normal.length_squared() < 0.0001:
				normal = tangent.cross(Vector3.RIGHT)

		normal = normal.normalized()

		var binormal: Vector3 = (
			tangent.cross(normal)
		).normalized()

		previous_normal = normal

		for j in range(sides):

			var angle: float = (
				TAU * float(j) / float(sides)
			)

			var radial: Vector3 = (
				normal * cos(angle)
				+ binormal * sin(angle)
			)

			ring_vertices.append(
				points[i] + radial * cable_radius
			)

			ring_normals.append(radial)

	# Connect the rings with triangles.
	immediate.surface_begin(
		Mesh.PRIMITIVE_TRIANGLES,
		cable.material
	)

	for i in range(points.size() - 1):

		for j in range(sides):

			var next_j: int = (j + 1) % sides

			var a: int = i * sides + j
			var b: int = i * sides + next_j

			var c: int = (i + 1) * sides + j
			var d: int = (i + 1) * sides + next_j

			add_mesh_vertex(
				immediate,
				ring_vertices,
				ring_normals,
				a
			)

			add_mesh_vertex(
				immediate,
				ring_vertices,
				ring_normals,
				c
			)

			add_mesh_vertex(
				immediate,
				ring_vertices,
				ring_normals,
				b
			)

			add_mesh_vertex(
				immediate,
				ring_vertices,
				ring_normals,
				b
			)

			add_mesh_vertex(
				immediate,
				ring_vertices,
				ring_normals,
				c
			)

			add_mesh_vertex(
				immediate,
				ring_vertices,
				ring_normals,
				d
			)

	immediate.surface_end()


func add_mesh_vertex(
	immediate: ImmediateMesh,
	vertices: PackedVector3Array,
	normals: PackedVector3Array,
	index: int
) -> void:

	immediate.surface_set_normal(normals[index])
	immediate.surface_add_vertex(vertices[index])
