extends BuilderConnections

# Attach this script to the EXISTING "Connections" node.
# Keep the original BuilderConnections script in your project: this script
# inherits its setup(), get_path_length(), curve sampling, glow and styling.
# No additional scene nodes are needed.

const PortRules = preload("res://scripts/puzzle_node/puzzle_port_rules.gd")

var bridge_modes: Dictionary = {}
var spent_bridges: Dictionary = {}
var player_blocked: Dictionary = {}
var preview_player_slot: String = ""
var player_drag_active: bool = false

# Purely visual animations; they never modify bridge routing.
var drag_highlight_amount: float = 0.0
var drag_highlight_tween: Tween
var last_placed_bridge: String = ""
var placement_flash_strength: float = 0.0
var placement_flash_tween: Tween


# Animate the visible pulse over a crossover without changing tick timing.
# A value of 1.55 makes it move about 55% faster at the top of the hop;
# movement immediately before/after the top compensates, so arrival ticks
# and all puzzle rules remain unchanged.
@export_category("Wire Jump Pulse")
@export_range(1.0, 2.0, 0.05) var wire_jump_peak_speed: float = 1.55

var _hops_cache_frame: int = -1
var _hops_cache_count: int = -1
var _hops_cache: Dictionary = {}


func set_bridge_rules(modes: Dictionary, spent: Dictionary) -> void:
	bridge_modes = modes.duplicate(true)
	spent_bridges = spent.duplicate(true)
	_hops_cache_frame = -1
	queue_redraw()


func set_player_blocked(blocked: Dictionary) -> void:
	player_blocked = blocked.duplicate(true)
	_hops_cache_frame = -1
	queue_redraw()


func set_player_slot_preview(bridge_id: String) -> void:
	if preview_player_slot != bridge_id:
		preview_player_slot = bridge_id
		queue_redraw()


func set_player_drag_active(active: bool) -> void:
	if player_drag_active == active:
		return
	player_drag_active = active
	if drag_highlight_tween != null:
		drag_highlight_tween.kill()
		drag_highlight_tween = null
	if active:
		drag_highlight_tween = create_tween().set_loops()
		drag_highlight_tween.tween_method(
			Callable(self, "_set_drag_highlight_amount"), 0.0, 1.0, 0.7
		).set_trans(Tween.TRANS_SINE)
		drag_highlight_tween.tween_method(
			Callable(self, "_set_drag_highlight_amount"), 1.0, 0.0, 0.7
		).set_trans(Tween.TRANS_SINE)
	else:
		drag_highlight_amount = 0.0
	queue_redraw()


func _set_drag_highlight_amount(value: float) -> void:
	drag_highlight_amount = value
	queue_redraw()


func flash_player_blocker_placement(bridge_id: String) -> void:
	# Visual confirmation after a successful drop; no simulation changes.
	if placement_flash_tween != null:
		placement_flash_tween.kill()
	last_placed_bridge = bridge_id
	placement_flash_strength = 1.0
	queue_redraw()
	placement_flash_tween = create_tween()
	placement_flash_tween.tween_method(
		Callable(self, "_set_placement_flash_strength"), 1.0, 0.0, 0.55
	).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	placement_flash_tween.tween_callback(Callable(self, "_clear_placement_flash"))


func _set_placement_flash_strength(value: float) -> void:
	placement_flash_strength = value
	queue_redraw()


func _clear_placement_flash() -> void:
	placement_flash_strength = 0.0
	last_placed_bridge = ""
	queue_redraw()


func _draw() -> void:
	if grid == null:
		return

	# Draw the lower wires first. An enabled crossover goes on top,
	# like a conventional electrical schematic's wire jump.
	var crossover_hops: Dictionary = _cached_crossover_hops()
	var draw_order: Array[int] = []
	for i in range(connections.size()):
		if not bool(connections[i].get("crossover", false)):
			draw_order.append(i)
	for i in range(connections.size()):
		if bool(connections[i].get("crossover", false)):
			draw_order.append(i)

	for index in draw_order:
		var connection: Dictionary = connections[index]
		var hops: Array = crossover_hops.get(index, [])
		var path: Array[Vector2i] = []
		for cell in connection.get("path", []):
			path.append(cell)
		if path.size() < 2:
			continue

		var length: float = get_path_length(path)
		if length <= 0.0:
			continue

		var bridge_id: String = PortRules.bridge_key(
			str(connection["from_uid"]), str(connection["to_uid"])
		)
		var mode: int = int(bridge_modes.get(bridge_id, 0))

		if spent_bridges.has(bridge_id):
			# The single-use link is physically gone after a full crossing.
			_draw_spent_mark(path, length)
			continue

		if mode == 5 and player_blocked.has(bridge_id):
			_draw_inactive_line(path, length, hops)
			_draw_player_blocked_mark(path, length)
			if last_placed_bridge == bridge_id and placement_flash_strength > 0.0:
				_draw_placement_flash(path, length)
			continue
		if mode == 4:
			_draw_inactive_line(path, length, hops)
		else:
			if hops.is_empty():
				_draw_connection_line(path, length)
			else:
				_draw_hopped_line(path, length, hops, line_color, line_width)
			if enable_line_glow:
				_draw_moving_glow(path, length, index)

		_draw_rule_marker(path, length, mode)
		if mode == 5 and player_drag_active:
			var spot: Vector2 = _visual_point_local(path, length * 0.5)
			var hovered: bool = preview_player_slot == bridge_id
			if hovered:
				# Strong mint-green magnetic landing target. The moving ring
				# makes it clear the drop can be released here.
				draw_circle(spot, 21.0 + drag_highlight_amount * 3.0, Color(0.13, 0.87, 0.67, 0.13))
				draw_arc(
					spot, 14.0 + drag_highlight_amount * 2.0,
					0.0, TAU, 40, Color("#3AF3BD"), 4.0, true
				)
				draw_circle(spot, 4.0, Color("#E0FFF3"))
			else:
				# All eligible sockets remain visible even while hovering
				# a different one.
				draw_arc(
					spot, 11.0 + drag_highlight_amount * 2.0,
					0.0, TAU, 32, Color("#59D8EB"), 2.5, true
				)


func _draw_player_blocked_mark(path: Array[Vector2i], length: float) -> void:
	var middle: Vector2 = _visual_point_local(path, length * 0.5)
	# A solid capped socket instead of the hollow, still available one.
	draw_circle(middle, 9.0, Color("#374957"))
	draw_arc(middle, 9.0, 0.0, TAU, 32, Color("#FF987D"), 2.0, true)
	draw_line(middle + Vector2(-4.0, -4.0), middle + Vector2(4.0, 4.0), Color.WHITE, 2.3, true)
	draw_line(middle + Vector2(-4.0, 4.0), middle + Vector2(4.0, -4.0), Color.WHITE, 2.3, true)


func _draw_placement_flash(path: Array[Vector2i], length: float) -> void:
	var center: Vector2 = _visual_point_local(path, length * 0.5)
	var expanded: float = 1.0 - placement_flash_strength
	draw_arc(
		center, 12.0 + 21.0 * expanded,
		0.0, TAU, 48,
		Color(0.19, 0.94, 0.68, placement_flash_strength),
		3.0, true
	)


func _draw_inactive_line(path: Array[Vector2i], length: float, hops: Array = []) -> void:
	_draw_hopped_line(path, length, hops, Color("#6A7784"), maxf(2.0, line_width * 0.55))


func _draw_spent_mark(path: Array[Vector2i], length: float) -> void:
	var midpoint: Vector2 = _visual_point_local(path, length * 0.5)
	var inactive: Color = Color("#73808B")
	draw_line(midpoint + Vector2(-5, -5), midpoint + Vector2(5, 5), inactive, 2.0, true)
	draw_line(midpoint + Vector2(-5, 5), midpoint + Vector2(5, -5), inactive, 2.0, true)


func _draw_rule_marker(path: Array[Vector2i], length: float, mode: int) -> void:
	if mode == 0:
		return
	if mode == 5:
		# Empty hollow slot awaiting a dragged player blocker.
		var slot: Vector2 = _visual_point_local(path, length * 0.5)
		draw_circle(slot, 7.0, Color("#FFFFFF"))
		draw_circle(slot, 4.5, Color("#0E7490"))
		return
	var center: Vector2 = _visual_point_local(path, length * 0.5)

	if mode == 3:
		# One-shot fuse.
		draw_circle(center, 5.2, Color("#E9AB4E"))
		draw_circle(center, 2.2, Color("#FFF4D8"))
		return

	if mode == 4:
		# Permanently blocked.
		draw_circle(center, 6.0, Color("#6A7784"))
		draw_line(center + Vector2(-4, -4), center + Vector2(4, 4), Color.WHITE, 2.0, true)
		draw_line(center + Vector2(-4, 4), center + Vector2(4, -4), Color.WHITE, 2.0, true)
		return

	# Directional diode marker. An arrow points in the permitted direction.
	var p0: Vector2 = _visual_point_local(path, maxf(0.0, length * 0.5 - 0.22))
	var p1: Vector2 = _visual_point_local(path, minf(length, length * 0.5 + 0.22))
	var direction: Vector2 = (p1 - p0).normalized()
	if direction.length_squared() < 0.0001:
		return
	if mode == 2:
		direction = -direction
	var side: Vector2 = direction.orthogonal()
	draw_circle(center, 7.0, Color("#1D526A"))
	draw_colored_polygon(PackedVector2Array([
		center + direction * 5.0,
		center - direction * 3.0 + side * 4.0,
		center - direction * 3.0 - side * 4.0
	]), Color("#E5FCFF"))


# ============================================================
# SCHEMATIC WIRE JUMPS — NO SHARED JUNCTION
#
# At a crossing, the lower line remains perfectly straight while
# the upper line becomes a small semicircular hump. There is no
# background-coloured cutout, so the lower line is not interrupted.
# Pulses are still routed by the existing graph, not by artwork.
# ============================================================

func _get_crossover_hops() -> Dictionary:
	var result: Dictionary = {}
	if grid == null or connections.size() < 2:
		return result

	var shape: SquarePuzzleGrid = grid as SquarePuzzleGrid
	if shape != null and shape.is_honeycomb():
		return result

	var axis_maps: Array[Dictionary] = []
	for connection in connections:
		axis_maps.append(_path_axis_map(connection.get("path", [])))

	for upper_index in range(connections.size()):
		var upper: Dictionary = connections[upper_index]
		var upper_enabled: bool = bool(upper.get("crossover", false))
		if not upper_enabled:
			continue
		var upper_key: String = PortRules.bridge_key(
			str(upper["from_uid"]), str(upper["to_uid"])
		)
		if spent_bridges.has(upper_key) or player_blocked.has(upper_key):
			continue

		var upper_axes: Dictionary = axis_maps[upper_index]
		var hops: Array[Dictionary] = []
		var seen: Dictionary = {}
		for lower_index in range(connections.size()):
			if lower_index == upper_index:
				continue
			var lower: Dictionary = connections[lower_index]
			var lower_enabled: bool = bool(lower.get("crossover", false))
			# A crossover-enabled bridge goes above a normal bridge.
			# When both are enabled, the later bridge is above.
			if lower_enabled and upper_index < lower_index:
				continue
			var lower_key: String = PortRules.bridge_key(
				str(lower["from_uid"]), str(lower["to_uid"])
			)
			if spent_bridges.has(lower_key):
				continue

			var lower_axes: Dictionary = axis_maps[lower_index]
			for cell in upper_axes.keys():
				if not lower_axes.has(cell) or seen.has(cell):
					continue
				var upper_axis: int = int(upper_axes[cell])
				var lower_axis: int = int(lower_axes[cell])
				# Straight, perpendicular crossings only. Neither
				# end point can become a hidden junction.
				if upper_axis != 1 and upper_axis != 2:
					continue
				if lower_axis != 1 and lower_axis != 2:
					continue
				if upper_axis == lower_axis:
					continue

				var tangent: Vector2 = _crossover_tangent(
					upper.get("path", []), cell, upper_axis
				)
				if tangent.length_squared() < 0.9:
					continue

				# Horizontal wires always jump UP, regardless of
				# which direction the bridge was authored.
				# Vertical wires jump RIGHT.
				var normal: Vector2 = tangent.orthogonal().normalized()
				if upper_axis == 1 and normal.y > 0.0:
					normal = -normal
				if upper_axis == 2 and normal.x < 0.0:
					normal = -normal

				var center: Vector2 = to_local(
					grid.to_global(grid.cell_to_local(cell))
				)
				hops.append({
					"center": center,
					"tangent": tangent,
					"normal": normal,
					"cell": cell
				})
				seen[cell] = true

		if not hops.is_empty():
			result[upper_index] = hops

	return result


func _path_axis_map(raw_path: Array) -> Dictionary:
	var axes: Dictionary = {}
	if raw_path.size() < 2:
		return axes
	for i in range(raw_path.size() - 1):
		var a: Vector2i = raw_path[i]
		var b: Vector2i = raw_path[i + 1]
		var delta: Vector2i = b - a
		var length: int = maxi(absi(delta.x), absi(delta.y))
		if length == 0:
			continue
		var direction: Vector2i = Vector2i(signi(delta.x), signi(delta.y))
		var mask: int = 3
		if delta.y == 0:
			mask = 1
		elif delta.x == 0:
			mask = 2
		for step in range(length + 1):
			var cell: Vector2i = a + direction * step
			if cell == raw_path[0] or cell == raw_path[raw_path.size() - 1]:
				continue
			axes[cell] = int(axes.get(cell, 0)) | mask
	return axes


func _crossover_tangent(raw_path: Array, cell: Vector2i, axis: int) -> Vector2:
	for i in range(raw_path.size() - 1):
		var a: Vector2i = raw_path[i]
		var b: Vector2i = raw_path[i + 1]
		var crosses_cell: bool = false
		if axis == 1 and a.y == cell.y:
			crosses_cell = mini(a.x, b.x) <= cell.x and maxi(a.x, b.x) >= cell.x
		elif axis == 2 and a.x == cell.x:
			crosses_cell = mini(a.y, b.y) <= cell.y and maxi(a.y, b.y) >= cell.y
		if crosses_cell:
			var world_a: Vector2 = grid.to_global(grid.cell_to_local(a))
			var world_b: Vector2 = grid.to_global(grid.cell_to_local(b))
			return (to_local(world_b) - to_local(world_a)).normalized()
	return Vector2.ZERO


func _hopped_visual_point(
	path: Array[Vector2i], distance: float, hops: Array
) -> Vector2:
	# IMPORTANT: Do not call _visual_point_local() here. In the base
	# BuilderConnections class that helper calls get_visual_point(), which
	# dispatches back to this subclass override and overflows the stack.
	# Call the original implementation explicitly to avoid recursion.
	var raw_grid_point: Vector2 = super.get_visual_point(path, distance)
	var point: Vector2 = to_local(grid.to_global(raw_grid_point))
	var half_width: float = 10.0
	var hop_height: float = 6.0
	for hop in hops:
		var center: Vector2 = hop["center"]
		var tangent: Vector2 = hop["tangent"]
		var normal: Vector2 = hop["normal"]
		var delta: Vector2 = point - center
		var across: float = delta.dot(tangent)
		var sideways: float = absf(delta.dot(normal))
		if absf(across) < half_width and sideways < 2.5:
			var t: float = (across + half_width) / (2.0 * half_width)
			point += normal * (sin(PI * t) * hop_height)
	return point


func _draw_hopped_line(
	path: Array[Vector2i], length: float, hops: Array,
	color: Color, width: float
) -> void:
	var points := PackedVector2Array()
	# More samples than the normal straight line, so the 20-pixel
	# hump is visibly smooth even on a zoomed-in puzzle.
	var samples: int = maxi(32, int(ceil(length / maxf(SAMPLE_STEP * 0.3, 0.01))) + 1)
	for i in range(samples):
		var d: float = length * float(i) / float(samples - 1)
		points.append(_hopped_visual_point(path, d, hops))
	draw_polyline(points, color, width, true)


# ============================================================
# PULSE POSITION ON A SCHEMATIC WIRE JUMP
#
# TestLevel calls get_visual_point() for the pulse head AND its
# trail. Overriding it here makes both follow the same hump as the
# drawn wire, including when a pulse travels in the reverse direction.
# ============================================================

func get_visual_point(path: Array[Vector2i], distance: float) -> Vector2:
	# The parent returns a GRID-local position. Preserve that exact
	# behaviour when the bridge has no hop.
	var original: Vector2 = super.get_visual_point(path, distance)
	if grid == null or path.size() < 2:
		return original

	var hops: Array = _hops_for_pulse_path(path)
	if hops.is_empty():
		return original

	# Bend speed is visual only: the warped progress starts and ends
	# at the same position on the same tick as the unwarped progress.
	var visual_distance: float = _warp_distance_near_hops(path, distance, hops)
	var jumped_local: Vector2 = _hopped_visual_point(path, visual_distance, hops)

	# _hopped_visual_point is Connections-local, while TestLevel
	# expects the same grid-local coordinates as the parent method.
	return grid.to_local(to_global(jumped_local))


func _cached_crossover_hops() -> Dictionary:
	# Drawing a pulse trail asks for many positions per frame. Cache the
	# geometric intersections for that frame instead of rebuilding the
	# complete bridge/bridge crossing map for every trail sample.
	var frame: int = Engine.get_process_frames()
	if _hops_cache_frame != frame or _hops_cache_count != connections.size():
		_hops_cache = _get_crossover_hops()
		_hops_cache_frame = frame
		_hops_cache_count = connections.size()
	return _hops_cache


func _hops_for_pulse_path(path: Array[Vector2i]) -> Array:
	var all_hops: Dictionary = _cached_crossover_hops()
	if all_hops.is_empty():
		return []

	for index in all_hops.keys():
		var authored: Array = connections[int(index)].get("path", [])
		if _paths_same_or_reversed(authored, path):
			return all_hops[index]
	return []


func _paths_same_or_reversed(authored: Array, moving: Array[Vector2i]) -> bool:
	if authored.size() != moving.size() or moving.size() < 2:
		return false

	var forward: bool = true
	var backward: bool = true
	var n: int = moving.size()
	for i in range(n):
		if authored[i] != moving[i]:
			forward = false
		if authored[n - i - 1] != moving[i]:
			backward = false
		if not forward and not backward:
			return false
	return forward or backward


func _warp_distance_near_hops(
	path: Array[Vector2i], distance: float, hops: Array
) -> float:
	var length: float = get_path_length(path)
	var original_distance: float = clampf(distance, 0.0, length)
	var result: float = original_distance
	var boost: float = clampf(wire_jump_peak_speed - 1.0, 0.0, 1.0)
	if boost <= 0.001:
		return result

	for hop in hops:
		var cell: Vector2i = hop.get("cell", Vector2i(-999999, -999999))
		var measure: Dictionary = _measure_cell_along_path(path, cell)
		if measure.is_empty():
			continue

		var hop_center: float = float(measure["distance"])
		var pixels_per_cell: float = float(measure["pixels_per_cell"])
		# Match the half-width used by _hopped_visual_point: 10 pixels.
		var half_width_cells: float = 10.0 / maxf(0.001, pixels_per_cell)
		var u: float = (original_distance - hop_center) / half_width_cells
		if absf(u) >= 1.0:
			continue

		# Compact smooth speed-up: derivative is 1 + boost at the
		# centre of the hump and exactly 1 at its two endpoints.
		# This returns to zero offset at both ends, so the bridge's
		# actual simulation duration and arrival time never change.
		var envelope: float = 1.0 - u * u
		result += half_width_cells * boost * u * envelope * envelope

	return clampf(result, 0.0, length)


func _measure_cell_along_path(
	path: Array[Vector2i], cell: Vector2i
) -> Dictionary:
	var travelled: float = 0.0
	for i in range(path.size() - 1):
		var a: Vector2i = path[i]
		var b: Vector2i = path[i + 1]
		var dx: int = b.x - a.x
		var dy: int = b.y - a.y
		var step_count: int = maxi(absi(dx), absi(dy))
		if step_count <= 0:
			continue

		var delta: Vector2i = Vector2i(signi(dx), signi(dy))
		var from_start: int = maxi(absi(cell.x - a.x), absi(cell.y - a.y))
		if from_start <= step_count and a + delta * from_start == cell:
			var world_a: Vector2 = grid.to_global(grid.cell_to_local(a))
			var world_b: Vector2 = grid.to_global(grid.cell_to_local(b))
			var visual_step_pixels: float = (
				to_local(world_b) - to_local(world_a)
			).length() / float(step_count)
			return {
				"distance": travelled + float(from_start),
				"pixels_per_cell": visual_step_pixels
			}

		travelled += float(step_count)
	return {}
