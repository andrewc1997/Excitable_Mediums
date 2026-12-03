
extends SkeletonIK3D


func _ready() -> void:

	var skeleton: Skeleton3D = get_parent() as Skeleton3D

	if skeleton == null:
		push_error("IK is not a child of Skeleton3D")
		return

	var root_id: int = skeleton.find_bone(root_bone)
	var tip_id: int = skeleton.find_bone(tip_bone)

	print("")
	print("================================")
	print("IK DIAGNOSTIC: ", name)
	print("================================")

	print("Root ID: ", root_id)
	print("Tip ID: ", tip_id)

	if root_id == -1 or tip_id == -1:
		push_error("Invalid root or tip bone")
		return

	var chain: Array[int] = []
	var current_id: int = tip_id
	var valid_chain: bool = false

	while current_id != -1:

		chain.push_front(current_id)

		if current_id == root_id:
			valid_chain = true
			break

		current_id = skeleton.get_bone_parent(
			current_id
		)

	print("Valid chain: ", valid_chain)
	print("Number of bones: ", chain.size())

	if not valid_chain:
		push_error("Root is not an ancestor of tip")
		return

	var total_length: float = 0.0

	for i in range(chain.size()):

		var bone_id: int = chain[i]

		print(
			i, ": ",
			skeleton.get_bone_name(bone_id),
			" | Enabled: ",
			skeleton.is_bone_enabled(bone_id)
		)

		if i > 0:

			var previous_pose: Transform3D = \
				skeleton.get_bone_global_pose(
					chain[i - 1]
				)

			var current_pose: Transform3D = \
				skeleton.get_bone_global_pose(
					bone_id
				)

			var length: float = \
				previous_pose.origin.distance_to(
					current_pose.origin
				)

			total_length += length

			print("    Segment length: ", length)

	var marker: Node3D = \
		get_node_or_null(target_node) as Node3D

	if marker == null:
		push_error("Target node missing")
		return

	var root_position: Vector3 = \
		skeleton.get_bone_global_pose(
			root_id
		).origin

	var target_position: Vector3 = \
		skeleton.to_local(marker.global_position)

	var target_distance: float = \
		root_position.distance_to(target_position)

	print("Total arm length: ", total_length)
	print("Distance to target: ", target_distance)
	print("Target within reach: ",
		target_distance <= total_length)

	print("Skeleton scale: ", skeleton.global_transform.basis.get_scale())

	print("================================")

	influence = 1.0
	start()

	print("IK running: ", is_running())
