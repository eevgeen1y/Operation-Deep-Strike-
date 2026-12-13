@tool
extends EditorScript

# PREVIEW — check only; APPLY — create batches; RESTORE — undo all batches.
const MODE := "APPLY"
# Only this group is processed.
const GROUPS := ["curb"]
const CHUNK_SIZE := 20.0
const OUTPUT_NAME := "OptimizedCurbs"
const MARKER := "curb_multimesh_generated"
const PATHS := "original_curb_paths"

# Settings which must be identical within a batch.
const GEOMETRY_PROPERTIES := [
	"layers", "cast_shadow", "gi_mode", "lod_bias", "extra_cull_margin",
	"sorting_offset", "sorting_use_aabb_center", "ignore_occlusion_culling"
]

func _run() -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if root == null or root.scene_file_path.get_file() != "node_3d.tscn":
		push_error("Open node_3d.tscn before running this script.")
		return
	if MODE not in ["PREVIEW", "APPLY", "RESTORE"]:
		push_error("Invalid MODE.")
		return
	var output := root.get_node_or_null(OUTPUT_NAME) as Node3D
	if root.has_node(OUTPUT_NAME) and (output == null or not output.has_meta(MARKER)):
		push_error("Output name already used by an unrelated node.")
		return
	if MODE == "RESTORE":
		_restore(root, output)
		return
	var batches: Dictionary = {}
	var eligible := 0
	var skipped := 0
	for group_name in GROUPS:
		var group := root.get_node_or_null(NodePath(group_name))
		var nested_group := root.get_node_or_null(NodePath("bg_objects/" + group_name))
		if group != null and nested_group != null:
			push_error("Ambiguous curb group: both paths exist.")
			return
		if group == null:
			group = nested_group
		if group == null:
			print("GROUP NOT FOUND: ", group_name)
			continue
		for child in group.get_children():
			var panel := child as Node3D
			if panel == null or panel.owner != root:
				print("SKIP (not a local Node3D): ", child.name)
				skipped += 1
				continue
			if panel.top_level or not panel.is_visible_in_tree():
				continue
			var mesh_node := _find_safe_mesh(panel)
			if mesh_node == null:
				print("SKIP (unsupported visual setup): ", root.get_path_to(panel))
				skipped += 1
				continue
			var pos := mesh_node.global_position
			var chunk := Vector2i(floori(pos.x / CHUNK_SIZE), floori(pos.z / CHUNK_SIZE))
			var signature: Array = [group_name, chunk, mesh_node.mesh.get_instance_id(),
				_resource_id(mesh_node.material_override), _resource_id(mesh_node.material_overlay)]
			for prop in GEOMETRY_PROPERTIES:
				signature.append(mesh_node.get(prop))
			for i in range(mesh_node.mesh.get_surface_count()):
				signature.append(_resource_id(mesh_node.get_surface_override_material(i)))
			var key := str(signature)
			if not batches.has(key):
				batches[key] = []
			var bucket: Array = batches[key]
			bucket.append({"panel": panel, "mesh": mesh_node, "group": group_name})
			eligible += 1

	var planned_batches := 0
	var planned_panels := 0
	for value in batches.values():
		var entries: Array = value
		if entries.size() < 2:
			continue
		planned_batches += 1
		planned_panels += entries.size()
		print("BATCH: ", entries[0]["group"], " | curbs: ", entries.size())
	print("PLAN | eligible: ", eligible, " | batched: ", planned_panels,
		" | batches: ", planned_batches, " | skipped: ", skipped,
		" | singles: ", eligible - planned_panels)
	if MODE == "PREVIEW" or planned_batches == 0:
		return

	if output == null:
		output = Node3D.new()
		output.name = OUTPUT_NAME
		root.add_child(output)
		output.owner = root
		output.set_meta(MARKER, true)
	var paths: Array = output.get_meta(PATHS, [])
	var applied := 0
	for value in batches.values():
		var entries: Array = value
		if entries.size() < 2:
			continue
		if _create_batch(root, output, entries):
			for entry in entries:
				var panel: Node3D = entry["panel"]
				paths.append(String(root.get_path_to(panel)))
				panel.hide() # Only visibility changes; any collision remains active.
				applied += 1
			output.set_meta(PATHS, paths)
	EditorInterface.mark_scene_as_unsaved()
	print("DONE | mode: APPLY | curbs hidden: ", applied,
		" | total batches: ", output.get_child_count())

func _resource_id(resource: Resource) -> int:
	return 0 if resource == null else resource.get_instance_id()

# Accept only static, simple panels. Do not touch scripts, extra visuals or
# per-instance visibility ranges (they cannot be reproduced exactly by a batch).
func _find_safe_mesh(panel: Node3D) -> MeshInstance3D:
	var pending: Array[Node] = [panel]
	var result: MeshInstance3D = null
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node.get_script() != null:
			return null
		if node is AnimationPlayer or node is AnimationTree or node is Skeleton3D or node is RigidBody3D or node is CharacterBody3D or node is Area3D:
			return null
		if node is Node3D and node != panel and node.top_level:
			return null
		if node is VisualInstance3D:
			if not node is MeshInstance3D or result != null:
				return null
			result = node as MeshInstance3D
		for child in node.get_children():
			pending.append(child)
	if result == null or result.mesh == null or not result.is_visible_in_tree():
		return null
	if result.skin != null or result.transparency != 0.0:
		return null
	if result.global_transform.basis.determinant() <= 0.0:
		return null
	if result.visibility_range_begin != 0.0 or result.visibility_range_end != 0.0:
		return null
	if result.custom_aabb != AABB():
		return null
	if result.get_blend_shape_count() > 0:
		return null
	if not _safe_material(result.material_overlay):
		return null
	for i in range(result.mesh.get_surface_count()):
		if not _safe_material(result.get_active_material(i)):
			return null
		if result.get_surface_override_material(i) != null and not result.mesh is ArrayMesh:
			return null
	return result

func _safe_material(material: Material) -> bool:
	if material == null:
		return true
	if not material is BaseMaterial3D:
		return false
	# Transparent blended objects need individual sorting; leave those alone.
	var base := material as BaseMaterial3D
	return base.transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED,
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH]

func _create_batch(root: Node3D, output: Node3D, entries: Array) -> bool:
	var source: MeshInstance3D = entries[0]["mesh"]
	var shared_mesh: Mesh = source.mesh
	# Preserve per-surface overrides in a private copy, never edit imported mesh.
	for i in range(source.mesh.get_surface_count()):
		if source.get_surface_override_material(i) != null:
			var copy := source.mesh.duplicate() as ArrayMesh
			if copy == null:
				push_warning("Could not duplicate mesh; leaving panels unchanged.")
				return false
			for surface in range(source.mesh.get_surface_count()):
				var mat := source.get_surface_override_material(surface)
				if mat != null:
					copy.surface_set_material(surface, mat)
			shared_mesh = copy
			break
	var instance := MultiMeshInstance3D.new()
	instance.name = "%s_Batch_%03d" % [entries[0]["group"], output.get_child_count() + 1]
	instance.material_override = source.material_override
	instance.material_overlay = source.material_overlay
	for prop in GEOMETRY_PROPERTIES:
		instance.set(prop, source.get(prop))
	output.add_child(instance, true)
	instance.owner = root
	# Localize batch around its first panel, rather than world origin.
	instance.global_position = source.global_position
	var inv := instance.global_transform.affine_inverse()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = shared_mesh
	multimesh.instance_count = entries.size()
	var bounds := AABB()
	for i in range(entries.size()):
		var mesh_node: MeshInstance3D = entries[i]["mesh"]
		var local_transform := inv * mesh_node.global_transform
		multimesh.set_instance_transform(i, local_transform)
		var part_bounds: AABB = local_transform * shared_mesh.get_aabb()
		bounds = part_bounds if i == 0 else bounds.merge(part_bounds)
	multimesh.custom_aabb = bounds.grow(0.1)
	instance.multimesh = multimesh
	return true

func _restore(root: Node3D, output: Node3D) -> void:
	if output == null:
		print("RESTORE | no generated batches found.")
		return
	var paths: Array = output.get_meta(PATHS, [])
	# Abort rather than guessing if a panel has been moved/deleted/renamed.
	for path in paths:
		if not root.get_node_or_null(NodePath(path)) is Node3D:
			push_error("RESTORE aborted: original panel missing: " + String(path))
			return
	for path in paths:
		var panel := root.get_node(NodePath(path)) as Node3D
		panel.show()
	root.remove_child(output)
	output.queue_free()
	EditorInterface.mark_scene_as_unsaved()
	print("DONE | mode: RESTORE | curbs restored: ", paths.size())
