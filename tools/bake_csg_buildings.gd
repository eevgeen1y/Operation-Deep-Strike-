@tool
extends EditorScript

# Set false only after checking the preview and backing up the scene.
const PREVIEW_ONLY := false
const BUILDING_PATH := "RailPath3"
const BAKED_META := &"baked_csg_source"

func _run() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		push_error("Open the level scene first.")
		return
	var building := root.get_node_or_null(BUILDING_PATH)
	if building == null:
		push_error("Building not found: " + BUILDING_PATH)
		return

	var count := 0
	var skipped := 0
	# get_children() is a snapshot, so adding siblings is safe.
	for child in building.get_children():
		if not child is CSGShape3D:
			continue
		var source := child as CSGShape3D
		if not source.is_root_shape() or not source.is_visible_in_tree() or source.has_meta(BAKED_META):
			continue
		if not _safe_branch(source, root):
			print("SKIP (script, foreign owner or non-CSG child): ", source.name)
			skipped += 1
			continue

		var mesh := source.bake_static_mesh()
		if mesh == null or mesh.get_surface_count() == 0:
			print("SKIP (empty mesh): ", source.name)
			skipped += 1
			continue

		var shape: ConcavePolygonShape3D = null
		if source.use_collision:
			shape = source.bake_collision_shape()
			if shape == null or shape.get_faces().is_empty():
				print("SKIP (empty collision): ", source.name)
				skipped += 1
				continue

		count += 1
		print("BAKE: ", source.name, " | collision: ", source.use_collision)
		if PREVIEW_ONLY:
			continue

		var baked := MeshInstance3D.new()
		baked.name = String(source.name) + "_Baked"
		baked.mesh = mesh
		baked.transform = source.transform
		# Preserve the override that the built-in bake can omit.
		baked.material_override = source.material_override
		baked.material_overlay = source.material_overlay
		baked.layers = source.layers
		baked.cast_shadow = source.cast_shadow
		baked.transparency = source.transparency
		baked.extra_cull_margin = source.extra_cull_margin
		baked.gi_mode = source.gi_mode
		baked.visibility_range_begin = source.visibility_range_begin
		baked.visibility_range_begin_margin = source.visibility_range_begin_margin
		baked.visibility_range_end = source.visibility_range_end
		baked.visibility_range_end_margin = source.visibility_range_end_margin
		baked.visibility_range_fade_mode = source.visibility_range_fade_mode
		building.add_child(baked, true)
		baked.owner = root

		if shape != null:
			var body := StaticBody3D.new()
			body.name = "StaticBody3D"
			body.collision_layer = source.collision_layer
			body.collision_mask = source.collision_mask
			body.collision_priority = source.collision_priority
			baked.add_child(body)
			body.owner = root
			var collider := CollisionShape3D.new()
			collider.name = "CollisionShape3D"
			collider.shape = shape
			body.add_child(collider)
			collider.owner = root

		# Original stays in place for visual/physics verification.
		source.set_meta(BAKED_META, true)
		source.use_collision = false
		source.hide()

	if not PREVIEW_ONLY and count > 0:
		EditorInterface.mark_scene_as_unsaved()
	print("DONE | preview: ", PREVIEW_ONLY, " | ready: ", count, " | skipped: ", skipped)


func _safe_branch(node: CSGShape3D, root: Node) -> bool:
	if node.owner != root or node.get_script() != null or node.top_level:
		return false
	for child in node.get_children():
		if not child is CSGShape3D:
			return false
		if not _safe_branch(child as CSGShape3D, root):
			return false
	return true
