
@tool
extends EditorScript

# Replace this with the path to your original GLB.
const ORIGINAL_MODEL = "res://characters/Robot.glb"


func _run() -> void:

	var robot: Node = get_scene()

	if robot == null:
		push_error("Open Robot.tscn first.")
		return

	var packed := load(ORIGINAL_MODEL) as PackedScene

	if packed == null:
		push_error("Could not load original GLB.")
		return

	var original: Node = packed.instantiate()

	var skeleton := original.get_node_or_null(
		"Robot_Rig/Skeleton3D"
	) as Skeleton3D

	if skeleton == null:
		push_error("Original skeleton not found.")
		original.free()
		return

	fix_wrist(robot, original, skeleton, "L")
	fix_wrist(robot, original, skeleton, "R")

	original.free()

	print("Wrist alignment procedure finished.")


func fix_wrist(
	robot: Node,
	original: Node,
	skeleton: Skeleton3D,
	side: String
) -> void:

	var mesh_name: String = "Hand_Wrist_" + side

	var source := original.find_child(
		mesh_name, true, false
	) as MeshInstance3D

	var attachment := robot.find_child(
		"Wrist_Attachment_" + side,
		true,
		false
	) as BoneAttachment3D

	if source == null or attachment == null:
		push_error("Missing wrist nodes: " + side)
		return

	var wrist := attachment.get_node_or_null(
		mesh_name
	) as MeshInstance3D

	if wrist == null:
		push_error("Missing wrist mesh: " + side)
		return

	# Only use this method for rigid wrist meshes.
	if source.skin != null:
		push_warning("Original wrist is skinned: " + side)
		return

	var bone_id: int = skeleton.find_bone(
		"Wrist." + side
	)

	if bone_id == -1:
		push_error("Wrist bone not found: " + side)
		return

	# Original mesh transform relative to robot.
	var mesh_transform: Transform3D = \
		relative_transform(source, original)

	# Original wrist bone transform relative to robot.
	var bone_transform: Transform3D = (
		relative_transform(skeleton, original)
		* skeleton.get_bone_global_rest(bone_id)
	)

	# Remove any remaining skin binding.
	wrist.skeleton = NodePath("")
	wrist.skin = null
	wrist.top_level = false

	# Recover the original mesh and bone offset.
	wrist.transform = (
		bone_transform.affine_inverse()
		* mesh_transform
	)

	print("Aligned wrist: ", side)
	print("Position: ", wrist.position)
	print("Rotation: ", wrist.rotation_degrees)
	print("Scale: ", wrist.scale)


func relative_transform(
	node: Node3D,
	root: Node
) -> Transform3D:

	var result := Transform3D.IDENTITY
	var current: Node = node

	while current != null and current != root:

		if current is Node3D:
			result = current.transform * result

		current = current.get_parent()

	return result
