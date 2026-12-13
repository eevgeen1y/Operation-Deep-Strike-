@tool
extends EditorScript

# PREVIEW = read-only; APPLY = create boxes; RESTORE = remove boxes and restore ranges.
const MODE := "APPLY"
const ALLOW_200M_WALLS := true
const RANGE_BACKUP_META := &"wall_range_backups"
const BUILDINGS := ["sklad", "map_building1", "map_building2", "map_building3", "kpp"]
const OUTPUT_NAME := "AutoWallOccluders"
const GENERATED_META := &"auto_wall_occluders_generated"
const BAKED_META := &"baked_csg_source"
const MIN_HEIGHT := 2.0
const MIN_WIDTH := 2.5
const MAX_THICKNESS := 1.5
const INSET := 0.04 # metres removed from each side

func _run() -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if root == null:
		push_error("Open node_3d.tscn first.")
		return
	if MODE not in ["PREVIEW", "APPLY", "RESTORE"]:
		push_error("Unknown MODE: " + MODE)
		return
	var old := root.get_node_or_null(OUTPUT_NAME)
	if old != null and not old.has_meta(GENERATED_META):
		push_error("Output name already used by a manual node; nothing changed.")
		return
	if MODE == "RESTORE":
		if old != null:
			var records: Array = old.get_meta(RANGE_BACKUP_META, [])
			var restored := 0
			for record in records:
				var mesh := root.get_node_or_null(NodePath(record["path"])) as MeshInstance3D
				if mesh == null:
					push_warning("Cannot restore missing mesh: " + str(record["path"]))
					continue
				mesh.visibility_range_end = record["end"]
				mesh.visibility_range_end_margin = record["margin"]
				restored += 1
			root.remove_child(old)
			old.free()
			print("RANGES RESTORED: ", restored)
			EditorInterface.mark_scene_as_unsaved()
		print("DONE | mode: RESTORE | generated occluders removed")
		return

	if MODE == "APPLY" and old != null:
		push_error("Generated branch already exists. Run RESTORE first, then PREVIEW and APPLY.")
		return
	var range_parents: Dictionary = {}
	_collect_visibility_parents(root, range_parents)
	var enabled := bool(ProjectSettings.get_setting("rendering/occlusion_culling/use_occlusion_culling", false))
	print("OCCLUSION SETTING: ", enabled)
	var plan: Array[Dictionary] = []
	var skipped := 0
	var found := 0
	var range_changes := 0
	for group_path in BUILDINGS:
		var building := root.get_node_or_null(NodePath(group_path))
		if building == null:
			print("GROUP NOT FOUND: ", group_path)
			continue
		found += 1
		print("GROUP: ", group_path)
		var direct_csg := 0
		var direct_mesh := 0
		for item in building.get_children():
			if item is CSGShape3D:
				direct_csg += 1
			elif item is MeshInstance3D:
				direct_mesh += 1
		print("GROUP CONTENTS | direct CSG: ", direct_csg, " | direct mesh: ", direct_mesh)
		var candidates: Array[CSGShape3D] = []
		_collect_csg(building, candidates)
		print("GROUP CONTENTS | recursive CSG roots: ", candidates.size())
		for source in candidates:
			var info := _candidate(source, root, range_parents)
			if info.has("reason"):
				print("SKIP: ", source.name, " | ", info["reason"])
				skipped += 1
				continue
			plan.append(info)
			if info["remove_range"]:
				range_changes += 1
			print("WALL: ", root.get_path_to(source), " | size: ", info["size"], " | remove 200m range: ", info["remove_range"])
	print("PLAN | groups: ", found, " | ready: ", plan.size(), " | skipped: ", skipped, " | ranges to remove: ", range_changes)
	if MODE == "PREVIEW":
		return
	if not enabled:
		push_error("Enable Use Occlusion Culling in Project Settings first. Nothing changed.")
		return
	if plan.is_empty():
		print("APPLY cancelled: no safe candidates; existing nodes unchanged.")
		return

	# Only validated walls lose their end range; keep a persistent rollback record.
	var backups: Array[Dictionary] = []
	var output := Node3D.new()
	output.name = OUTPUT_NAME
	output.set_meta(GENERATED_META, true)
	root.add_child(output)
	output.owner = root
	# World-space dimensions below already include original object scale.
	output.top_level = true
	output.global_transform = Transform3D.IDENTITY
	for info in plan:
		var mesh := root.get_node_or_null(NodePath(info["mesh_path"])) as MeshInstance3D
		if info["remove_range"]:
			backups.append({"path": info["mesh_path"], "end": mesh.visibility_range_end, "margin": mesh.visibility_range_end_margin})
			mesh.visibility_range_end = 0.0
			mesh.visibility_range_end_margin = 0.0
		var instance := OccluderInstance3D.new()
		var box := BoxOccluder3D.new()
		box.size = info["size"]
		instance.occluder = box
		instance.name = String(info["name"])
		output.add_child(instance, true)
		instance.owner = root
		instance.global_transform = info["transform"]
		instance.set_meta(&"source_wall", String(info["path"]))
	output.set_meta(RANGE_BACKUP_META, backups)
	EditorInterface.mark_scene_as_unsaved()
	print("DONE | mode: APPLY | occluders created: ", plan.size(), " | ranges removed: ", backups.size())


func _collect_csg(node: Node, result: Array[CSGShape3D]) -> void:
	for child in node.get_children():
		if child is CSGShape3D:
			result.append(child as CSGShape3D)
		elif not child is MeshInstance3D and not child is CollisionObject3D:
			_collect_csg(child, result)


func _collect_visibility_parents(node: Node, result: Dictionary) -> void:
	if node is Node3D:
		var geometry := node as Node3D
		if not geometry.visibility_parent.is_empty():
			var target := geometry.get_node_or_null(geometry.visibility_parent)
			if target != null:
				result[target.get_instance_id()] = true
	for child in node.get_children():
		_collect_visibility_parents(child, result)


func _candidate(source: CSGShape3D, root: Node3D, range_parents: Dictionary) -> Dictionary:
	if not source is CSGBox3D:
		return _skip("not CSGBox3D")
	var wall := source as CSGBox3D
	if not wall.has_meta(BAKED_META) or not bool(wall.get_meta(BAKED_META)):
		return _skip("not marked as baked")
	if wall.visible or not wall.is_root_shape() or wall.get_child_count() != 0 or wall.flip_faces:
		return _skip("visible, nested, inverted or boolean children")
	if wall.owner != root or wall.get_script() != null:
		return _skip("foreign owner or script")
	var parent := wall.get_parent()
	var baked := parent.get_node_or_null(NodePath(String(wall.name) + "_Baked")) as MeshInstance3D
	if baked == null or baked.mesh == null or baked.owner != root or not baked.is_visible_in_tree():
		return _skip("no matching visible baked mesh")
	if baked.get_script() != null or baked.skin != null or not baked.mesh is ArrayMesh:
		return _skip("script, skin or non-baked mesh")
	var array_mesh := baked.mesh as ArrayMesh
	if array_mesh.get_blend_shape_count() != 0:
		return _skip("script, skin or blend shapes")
	var ancestor: Node = parent
	while ancestor != null and ancestor != root:
		if ancestor.get_script() != null or ancestor is CollisionObject3D:
			return _skip("possibly dynamic parent")
		if ancestor is Node3D and not (ancestor as Node3D).visibility_parent.is_empty():
			return _skip("ancestor visibility dependency")
		ancestor = ancestor.get_parent()
	if not root.visibility_parent.is_empty():
		return _skip("root visibility dependency")
	if not baked.global_transform.is_equal_approx(wall.global_transform):
		return _skip("baked transform differs from source")
	if baked.layers != 1 or baked.transparency > 0.0 or baked.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		return _skip("nonstandard layers or visibility")
	if baked.visibility_range_begin > 0.0 or not baked.visibility_parent.is_empty() or range_parents.has(baked.get_instance_id()):
		return _skip("visibility begin or HLOD dependency")
	var remove_range := baked.visibility_range_end > 0.0
	if remove_range and (not ALLOW_200M_WALLS or not is_equal_approx(baked.visibility_range_end, 200.0) or not is_equal_approx(baked.visibility_range_end_margin, 5.0)):
		return _skip("unsupported visibility end: " + str(baked.visibility_range_end))
	if baked.material_overlay != null:
		return _skip("material overlay")
	for i in range(baked.mesh.get_surface_count()):
		var material := baked.get_active_material(i)
		if material == null:
			continue # engine default opaque material
		if not material is BaseMaterial3D:
			return _skip("shader or unknown material")
		var base := material as BaseMaterial3D
		if base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or base.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED or base.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED or base.proximity_fade_enabled or base.next_pass != null or base.grow or base.fixed_size or base.cull_mode == BaseMaterial3D.CULL_FRONT:
			return _skip("material may change visible coverage")
	# Validate that the visible mesh actually is a complete cuboid, not merely a box AABB.
	if not _is_closed_box(baked.mesh, wall.size):
		return _skip("baked mesh not a simple closed cuboid")

	var basis := baked.global_transform.basis
	var scale_abs := Vector3(basis.x.length(), basis.y.length(), basis.z.length())
	if minf(scale_abs.x, minf(scale_abs.y, scale_abs.z)) < 0.0001:
		return _skip("degenerate scale")
	var x := basis.x.normalized()
	var y := basis.y.normalized()
	var z := basis.z.normalized()
	if absf(x.dot(y)) > 0.001 or absf(x.dot(z)) > 0.001 or absf(y.dot(z)) > 0.001:
		return _skip("sheared transform")
	if absf(y.dot(Vector3.UP)) < 0.995:
		return _skip("not an upright wall")
	var size := wall.size * scale_abs
	var width := maxf(size.x, size.z)
	var thickness := minf(size.x, size.z)
	if size.y < MIN_HEIGHT or width < MIN_WIDTH or thickness > MAX_THICKNESS or thickness <= INSET * 2.0:
		return _skip("not within wall size thresholds: " + str(size))
	var rotation_basis := Basis(x, y, z)
	if rotation_basis.determinant() < 0.0:
		rotation_basis.x = -rotation_basis.x # symmetric cuboid; remove reflection
	return {
		"name": String(root.get_path_to(wall)).replace("/", "_"),
		"mesh_path": String(root.get_path_to(baked)),
		"remove_range": remove_range,
		"path": root.get_path_to(wall),
		"size": size - Vector3.ONE * INSET * 2.0,
		"transform": Transform3D(rotation_basis.orthonormalized(), baked.global_position)
	}


func _skip(reason: String) -> Dictionary:
	return {"reason": reason}


func _is_closed_box(mesh: Mesh, size: Vector3) -> bool:
	# Exactly twelve triangles, two per face, each using corners of the original box.
	# Rejects openings, chamfers, edited meshes and complex CSG rather than guessing.
	var faces := mesh.get_faces()
	if faces.size() != 36:
		return false
	var half := size * 0.5
	var eps := 0.001
	if minf(half.x, minf(half.y, half.z)) <= eps:
		return false
	var triangles: Array = [[], [], [], [], [], []]
	for i in range(0, faces.size(), 3):
		var masks: Array[int] = []
		for j in range(3):
			var v := faces[i + j]
			var mask := 0
			for axis in range(3):
				if absf(absf(v[axis]) - half[axis]) > eps:
					return false
				if v[axis] > 0.0:
					mask |= 1 << axis
			if mask in masks:
				return false
			masks.append(mask)
		var face_id := -1
		for axis in range(3):
			var bit := 1 << axis
			if (masks[0] & bit) == (masks[1] & bit) and (masks[0] & bit) == (masks[2] & bit):
				face_id = axis * 2 + int((masks[0] & bit) != 0)
				break
		if face_id < 0:
			return false
		triangles[face_id].append(masks)
	for face_id in range(6):
		var pair: Array = triangles[face_id]
		if pair.size() != 2:
			return false
		var shared: Array[int] = []
		for mask in pair[0]:
			if mask in pair[1]:
				shared.append(mask)
		if shared.size() != 2:
			return false
		# Shared edge must be the diagonal across that face, not a perimeter edge.
		var diff := shared[0] ^ shared[1]
		if diff != (7 ^ (1 << int(face_id / 2.0))):
			return false
	return true
