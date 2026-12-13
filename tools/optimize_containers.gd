@tool
extends EditorScript

# PREVIEW: read-only; APPLY: create batches; RESTORE: undo this tool's batches.
const MODE := "APPLY"
# Empty = auto-detect. Set exact scene-relative path if necessary.
const GROUP_PATH := ""
const CHUNK_SIZE := 40.0
const OUTPUT_NAME := "OptimizedContainers"
const MARKER := "container_multimesh_generated"
const PATHS := "original_container_paths"
const GEOMETRY_PROPERTIES := [
	"layers", "cast_shadow", "gi_mode", "lod_bias", "extra_cull_margin",
	"sorting_offset", "sorting_use_aabb_center", "ignore_occlusion_culling"
]

func _run() -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if root == null or root.scene_file_path.get_file() != "node_3d.tscn":
		push_error("Open node_3d.tscn first.")
		return
	if MODE not in ["PREVIEW", "APPLY", "RESTORE"]:
		push_error("Invalid MODE.")
		return
	var output := root.get_node_or_null(OUTPUT_NAME) as Node3D
	if root.has_node(OUTPUT_NAME) and (output == null or not output.has_meta(MARKER)):
		push_error("Output name belongs to another node.")
		return
	if MODE == "RESTORE":
		_restore(root, output)
		return
	var group := _find_group(root)
	if group == null:
		push_error("Container group not found or ambiguous. Set GROUP_PATH to its exact path.")
		return
	print("GROUP: ", root.get_path_to(group))
	var buckets: Dictionary = {}
	var eligible := 0
	var skipped := 0
	for child in group.get_children():
		var panel := child as StaticBody3D
		if panel == null or panel.owner != root:
			print("SKIP (not local StaticBody3D): ", child.name)
			skipped += 1
			continue
		if panel.top_level or not panel.is_visible_in_tree():
			continue
		var meshes := _find_meshes(panel)
		if meshes.size() != 2:
			print("SKIP (unsupported visual setup): ", panel.name)
			skipped += 1
			continue
		var pos := panel.global_position
		var chunk := Vector2i(floori(pos.x / CHUNK_SIZE), floori(pos.z / CHUNK_SIZE))
		var signature: Array = [chunk]
		for source in meshes:
			signature.append(String(panel.get_path_to(source)))
			signature.append(source.mesh.get_instance_id())
			signature.append(_resource_id(source.material_override))
			signature.append(_resource_id(source.material_overlay))
			for prop in GEOMETRY_PROPERTIES:
				signature.append(source.get(prop))
			for i in range(source.mesh.get_surface_count()):
				signature.append(_resource_id(source.get_surface_override_material(i)))
		var key := str(signature)
		if not buckets.has(key):
			buckets[key] = []
		var bucket: Array = buckets[key]
		bucket.append({"panel": panel, "meshes": meshes})
		eligible += 1
	var planned_groups := 0
	var planned_panels := 0
	for value in buckets.values():
		var entries: Array = value
		if entries.size() < 2:
			continue
		planned_groups += 1
		planned_panels += entries.size()
		print("BATCH: ", entries[0]["panel"].name, " | containers: ", entries.size(), " | meshes: 2")
	print("PLAN | eligible: ", eligible, " | batched: ", planned_panels,
		" | groups: ", planned_groups, " | batches: ", planned_groups * 2,
		" | skipped: ", skipped, " | singles: ", eligible - planned_panels)
	if MODE == "PREVIEW" or planned_groups == 0:
		return
	if output == null:
		output = Node3D.new()
		output.name = OUTPUT_NAME
		root.add_child(output)
		output.owner = root
		output.set_meta(MARKER, true)
	var paths: Array = output.get_meta(PATHS, [])
	var applied := 0
	for value in buckets.values():
		var entries: Array = value
		if entries.size() < 2:
			continue
		# Build both batches before hiding any original panel.
		var created: Array[MultiMeshInstance3D] = []
		for mesh_index in range(2):
			var instance := _create_batch(root, output, entries, mesh_index)
			if instance == null:
				break
			created.append(instance)
		if created.size() != 2:
			for instance in created:
				output.remove_child(instance)
				instance.free()
			push_warning("Incomplete batch; original containers left unchanged.")
			continue
		for entry in entries:
			var panel: StaticBody3D = entry["panel"]
			paths.append(String(root.get_path_to(panel)))
			panel.hide() # Collisions remain enabled.
			applied += 1
		output.set_meta(PATHS, paths)
	EditorInterface.mark_scene_as_unsaved()
	print("DONE | mode: APPLY | containers hidden: ", applied,
		" | total batches: ", output.get_child_count())

func _find_group(root: Node3D) -> Node:
	if GROUP_PATH != "":
		return root.get_node_or_null(NodePath(GROUP_PATH))
	var parents: Array[Node] = [root]
	var bg := root.get_node_or_null("bg_objects")
	if bg != null:
		parents.append(bg)
	var matches: Array[Node] = []
	for parent in parents:
		for child in parent.get_children():
			if String(child.name).to_lower() in ["containers", "contauners", "contaners", "container"]:
				matches.append(child)
			elif String(child.name).to_lower().begins_with("cont") and child.get_child_count() > 0:
				# Also support the spelling used in the scene tree if it differs.
				var first := child.get_child(0)
				if first is StaticBody3D and String(first.name).to_lower().begins_with("container"):
					matches.append(child)
	return matches[0] if matches.size() == 1 else null

func _resource_id(resource: Resource) -> int:
	return 0 if resource == null else resource.get_instance_id()

func _find_meshes(panel: StaticBody3D) -> Array[MeshInstance3D]:
	var pending: Array[Node] = [panel]
	var result: Array[MeshInstance3D] = []
	while not pending.is_empty():
		var node: Node = pending.pop_back()
		if node.get_script() != null:
			return []
		if node is AnimationPlayer or node is AnimationTree or node is Skeleton3D or node is RigidBody3D or node is CharacterBody3D or node is Area3D:
			return []
		if node is Node3D and node != panel and node.top_level:
			return []
		if node is VisualInstance3D:
			if not node is MeshInstance3D:
				return []
			var mesh_node := node as MeshInstance3D
			if not _safe_mesh(mesh_node):
				return []
			result.append(mesh_node)
		for child in node.get_children():
			pending.append(child)
	result.sort_custom(func(a: MeshInstance3D, b: MeshInstance3D) -> bool:
		return String(panel.get_path_to(a)) < String(panel.get_path_to(b)))
	return result

func _safe_mesh(source: MeshInstance3D) -> bool:
	if source.mesh == null or not source.is_visible_in_tree():
		return false
	if source.skin != null or source.transparency != 0.0:
		return false
	if source.global_transform.basis.determinant() <= 0.0:
		return false
	if source.visibility_range_begin != 0.0 or source.visibility_range_end != 0.0:
		return false
	if source.custom_aabb != AABB() or source.get_blend_shape_count() > 0:
		return false
	if not _safe_material(source.material_overlay):
		return false
	for i in range(source.mesh.get_surface_count()):
		if not _safe_material(source.get_active_material(i)):
			return false
		if source.get_surface_override_material(i) != null and not source.mesh is ArrayMesh:
			return false
	return true

func _safe_material(material: Material) -> bool:
	if material == null:
		return true
	if not material is BaseMaterial3D:
		return false
	var base := material as BaseMaterial3D
	return base.transparency in [BaseMaterial3D.TRANSPARENCY_DISABLED,
		BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, BaseMaterial3D.TRANSPARENCY_ALPHA_HASH]

func _create_batch(root: Node3D, output: Node3D, entries: Array, mesh_index: int) -> MultiMeshInstance3D:
	var source: MeshInstance3D = entries[0]["meshes"][mesh_index]
	var shared_mesh: Mesh = source.mesh
	for i in range(source.mesh.get_surface_count()):
		if source.get_surface_override_material(i) != null:
			var copy := source.mesh.duplicate() as ArrayMesh
			if copy == null:
				return null
			for surface in range(source.mesh.get_surface_count()):
				var mat := source.get_surface_override_material(surface)
				if mat != null:
					copy.surface_set_material(surface, mat)
			shared_mesh = copy
			break
	var instance := MultiMeshInstance3D.new()
	instance.name = "Container_%s_Batch_%03d" % [source.name, output.get_child_count() + 1]
	instance.material_override = source.material_override
	instance.material_overlay = source.material_overlay
	for prop in GEOMETRY_PROPERTIES:
		instance.set(prop, source.get(prop))
	output.add_child(instance, true)
	instance.owner = root
	instance.global_position = source.global_position
	var inv := instance.global_transform.affine_inverse()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = shared_mesh
	multimesh.instance_count = entries.size()
	var bounds := AABB()
	for i in range(entries.size()):
		var mesh_node: MeshInstance3D = entries[i]["meshes"][mesh_index]
		var local_transform := inv * mesh_node.global_transform
		multimesh.set_instance_transform(i, local_transform)
		var part_bounds: AABB = local_transform * shared_mesh.get_aabb()
		bounds = part_bounds if i == 0 else bounds.merge(part_bounds)
	multimesh.custom_aabb = bounds.grow(0.1)
	instance.multimesh = multimesh
	return instance

func _restore(root: Node3D, output: Node3D) -> void:
	if output == null:
		print("RESTORE | no generated batches found.")
		return
	var paths: Array = output.get_meta(PATHS, [])
	for path in paths:
		if not root.get_node_or_null(NodePath(path)) is StaticBody3D:
			push_error("RESTORE aborted: original container missing: " + String(path))
			return
	for path in paths:
		var panel := root.get_node(NodePath(path)) as StaticBody3D
		panel.show()
	root.remove_child(output)
	output.queue_free()
	EditorInterface.mark_scene_as_unsaved()
	print("DONE | mode: RESTORE | containers restored: ", paths.size())
