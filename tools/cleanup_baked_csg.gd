@tool
extends EditorScript

# PREVIEW is read-only. APPLY removes only the 65 previously audited roots.
# Save and test the scene before APPLY; keep a separate project backup.
const MODE := "APPLY"
const APPROVED_PATHS := [
	"sklad/CSGBox3D3",
	"sklad/CSGBox3D4",
	"sklad/CSGBox3D8",
	"sklad/CSGBox3D9",
	"sklad/CSGBox3D12",
	"sklad/CSGBox3D13",
	"sklad/CSGBox3D10",
	"sklad/CSGBox3D11",
	"sklad/CSGBox3D14",
	"sklad/CSGBox3D15",
	"sklad/CSGBox3D16",
	"sklad/CSGBox3D17",
	"sklad/CSGBox3D18",
	"sklad/CSGBox3D19",
	"sklad/CSGBox3D20",
	"sklad/CSGBox3D21",
	"sklad/CSGBox3D22",
	"sklad/CSGBox3D23",
	"sklad/CSGBox3D24",
	"sklad/CSGBox3D25",
	"sklad/CSGBox3D26",
	"sklad/CSGBox3D27",
	"sklad/CSGBox3D28",
	"sklad/CSGBox3D29",
	"sklad/CSGBox3D30",
	"sklad/CSGBox3D31",
	"sklad/CSGBox3D32",
	"sklad/CSGBox3D33",
	"sklad/CSGBox3D34",
	"sklad/CSGBox3D5",
	"sklad/CSGBox3D6",
	"sklad/CSGBox3D7",
	"map_building2/CSGBox3D67",
	"map_building2/CSGBox3D68",
	"map_building2/CSGBox3D69",
	"map_building2/CSGBox3D70",
	"map_building2/CSGBox3D71",
	"map_building2/CSGBox3D75",
	"map_building2/CSGBox3D77",
	"map_building2/CSGBox3D85",
	"map_building2/CSGBox3D87",
	"map_building2/CSGBox3D90",
	"map_building2/CSGBox3D91",
	"map_building2/CSGBox3D92",
	"map_building2/CSGBox3D88",
	"map_building2/CSGBox3D89",
	"map_building2/CSGBox3D93",
	"map_building2/CSGBox3D94",
	"map_building3/CSGBox3D55",
	"map_building3/CSGBox3D57",
	"map_building3/CSGBox3D58",
	"map_building3/CSGBox3D59",
	"map_building3/CSGBox3D60",
	"map_building3/CSGBox3D61",
	"map_building3/CSGBox3D65",
	"map_building3/CSGBox3D62",
	"map_building3/CSGBox3D64",
	"map_building3/CSGBox3D66",
	"kpp/CSGBox3D74",
	"kpp/CSGBox3D98",
	"kpp/CSGBox3D99",
	"kpp/CSGBox3D101",
	"kpp/CSGBox3D102",
	"kpp/CSGBox3D104",
	"kpp/CSGBox3D105",
]
const GROUPS := ["sklad", "map_building1", "map_building2", "map_building3", "kpp", "RailPath", "RailPath2", "RailPath3"]
const BAKED_META := &"baked_csg_source"

func _run() -> void:
	var root := EditorInterface.get_edited_scene_root()
	if root == null or not root is Node3D:
		push_error("Open the main level scene first.")
		return
	if MODE not in ["PREVIEW", "APPLY"]:
		push_error("MODE must be PREVIEW or APPLY")
		return
	if root.scene_file_path.get_file() != "node_3d.tscn":
		push_error("Open node_3d.tscn first")
		return
	var candidates: Array[CSGShape3D] = []
	var ready := 0
	var review := 0
	var skipped := 0
	for group_name in GROUPS:
		var group := root.get_node_or_null(NodePath(group_name))
		if group == null:
			print("GROUP MISSING: ", group_name)
			continue
		print("GROUP: ", group_name)
		for child in group.get_children():
			if not child is CSGShape3D:
				continue
			var source := child as CSGShape3D
			var result := _audit(source, root)
			var path := String(root.get_path_to(source))
			if result.begins_with("OK"):
				if path not in APPROVED_PATHS:
					skipped += 1
					print("KEEP: ", path, " | not in previous audit allowlist")
					continue
				ready += 1
				candidates.append(source)
				print("CANDIDATE: ", path, " | ", result)
			elif result.begins_with("REVIEW"):
				review += 1
				print("REVIEW: ", path, " | ", result)
			else:
				skipped += 1
				print("KEEP: ", path, " | ", result)
	print("PLAN | candidates: ", ready, " | manual review: ", review, " | kept: ", skipped)
	if MODE == "PREVIEW":
		print("DONE | mode: PREVIEW | deleted: 0")
		return
	if ready != APPROVED_PATHS.size():
		push_error("Audit changed; no deletion. Expected 65 candidates.")
		return
	# Save the existing scene before touching any nodes.
	var save_error := EditorInterface.save_scene()
	if save_error != OK:
		push_error("Cannot save original scene; no deletion.")
		return
	var original := ProjectSettings.globalize_path(root.scene_file_path)
	var backup_dir := ProjectSettings.globalize_path("user://csg_backups")
	var mkdir_error := DirAccess.make_dir_recursive_absolute(backup_dir)
	if mkdir_error != OK:
		push_error("Cannot create backup directory; no deletion.")
		return
	var stamp := Time.get_datetime_string_from_system().replace(":", "-") + "_" + str(Time.get_ticks_usec())
	var backup := backup_dir.path_join("node_3d_before_cleanup_" + stamp + ".tscn")
	if DirAccess.copy_absolute(original, backup) != OK:
		push_error("Cannot copy scene; no deletion.")
		return
	var original_hash := FileAccess.get_sha256(original)
	if original_hash.is_empty() or original_hash != FileAccess.get_sha256(backup):
		push_error("Backup verification failed; no deletion.")
		return
	print("BACKUP: ", backup)
	# Recheck every candidate after saving, before any deletion.
	for source in candidates:
		if not is_instance_valid(source) or not _audit(source, root).begins_with("OK"):
			push_error("Candidate changed after save; no deletion.")
			return
	EditorInterface.get_selection().clear()
	var deleted := 0
	for source in candidates:
		var path := String(root.get_path_to(source))
		source.get_parent().remove_child(source)
		source.queue_free()
		deleted += 1
		print("DELETED: ", path)
	EditorInterface.mark_scene_as_unsaved()
	print("DONE | mode: APPLY | deleted: ", deleted, " | save manually after inspection")

func _audit(source: CSGShape3D, root: Node) -> String:
	if not source.has_meta(BAKED_META) or not bool(source.get_meta(BAKED_META)):
		return "not marked by bake script"
	if source.visible or source.use_collision or not source.is_root_shape():
		return "source active or not a root CSG"
	var issue := _branch_issue(source, root)
	if not issue.is_empty():
		return issue
	var baked := source.get_parent().get_node_or_null(NodePath(String(source.name) + "_Baked")) as MeshInstance3D
	if baked == null or baked.owner != root or not baked.is_visible_in_tree():
		return "matching visible baked mesh missing"
	if baked.mesh == null or baked.mesh.get_surface_count() == 0 or baked.mesh.get_faces().is_empty():
		return "empty baked geometry"
	if not baked.global_transform.is_equal_approx(source.global_transform):
		return "REVIEW: transform differs"
	if baked.material_override != source.material_override or baked.material_overlay != source.material_overlay:
		return "REVIEW: material override or overlay differs"
	if baked.layers != source.layers or baked.cast_shadow != source.cast_shadow:
		return "REVIEW: render layers or shadow mode differs"
	for i in range(baked.mesh.get_surface_count()):
		if baked.get_active_material(i) == null:
			return "REVIEW: surface without explicit material"
	# The original bake script disables source.use_collision and does not
	# store its prior value. A missing body therefore cannot prove a match.
	var body := baked.get_node_or_null("StaticBody3D") as StaticBody3D
	if body == null:
		if String(source.get_parent().name) in ["RailPath", "RailPath2", "RailPath3"] and String(source.name) in ["CSGPolygon3D2", "CSGPolygon3D3"]:
			return "OK | no original collision (confirmed by rail bake logs)"
		return "REVIEW: original collision state unknown; no baked StaticBody3D"
	var collider := body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collider == null or collider.disabled or not collider.shape is ConcavePolygonShape3D:
		return "REVIEW: missing, disabled or unexpected collision shape"
	var shape := collider.shape as ConcavePolygonShape3D
	if shape.get_faces().is_empty() or body.owner != root or collider.owner != root:
		return "REVIEW: empty or unsaved collision"
	if not body.transform.is_equal_approx(Transform3D.IDENTITY) or not collider.transform.is_equal_approx(Transform3D.IDENTITY):
		return "REVIEW: collider transform differs from bake layout"
	if body.collision_layer != source.collision_layer or body.collision_mask != source.collision_mask:
		return "REVIEW: collision layer or mask differs"
	return "OK | baked mesh and collision present"

# Only a read-only audit. Nonpersistent editor connections to objects
# outside this scene are reported separately and do not block the audit.
# A candidate is NOT proof that external scripts never reference its path.
func _branch_issue(node: CSGShape3D, root: Node) -> String:
	var path := String(root.get_path_to(node))
	if node.owner != root:
		return "foreign owner: " + path
	if node.get_script() != null:
		return "attached script: " + path
	if node.top_level:
		return "top_level: " + path
	for group in node.get_groups():
		if not String(group).begins_with("_"):
			return "custom group: " + String(group) + " at " + path
	var ignored := 0
	for connection in node.get_incoming_connections():
		var signal_ref: Signal = connection["signal"]
		var sender: Object = signal_ref.get_object()
		if (int(connection["flags"]) & Object.CONNECT_PERSIST) != 0 or _in_scene(sender, root):
			return "incoming scene/persistent signal: " + String(signal_ref.get_name()) + " at " + path
		ignored += 1
	for entry in node.get_signal_list():
		for connection in node.get_signal_connection_list(entry["name"]):
			var callback: Callable = connection["callable"]
			var receiver: Object = callback.get_object()
			if (int(connection["flags"]) & Object.CONNECT_PERSIST) != 0 or _in_scene(receiver, root):
				return "outgoing scene/persistent signal: " + String(entry["name"]) + " at " + path
			ignored += 1
	if ignored > 0 or not node.get_groups().is_empty():
		print("DIAG: ", path, " | external nonpersistent connections: ", ignored, " | internal groups: ", node.get_groups())
	for child in node.get_children():
		if not child is CSGShape3D:
			return "non-CSG child: " + String(root.get_path_to(child))
		var issue := _branch_issue(child as CSGShape3D, root)
		if not issue.is_empty():
			return issue
	return ""

func _in_scene(object: Object, root: Node) -> bool:
	if not is_instance_valid(object) or not object is Node:
		return false
	var n := object as Node
	return n == root or root.is_ancestor_of(n)
