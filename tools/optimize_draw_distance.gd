@tool
extends EditorScript

# PREVIEW: report only. APPLY: set ranges. RESTORE: restore saved properties.
const MODE := "APPLY"
const DISTANCES := {
	"OptimizedCurbs": 80.0,
	"OptimizedBarriers": 100.0,
	"OptimizedFences": 120.0,
	"OptimizedContainers": 150.0,
}
const MARGIN := 5.0
const BACKUP := "draw_distance_original_v1"

func _run() -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if root == null or root.scene_file_path.get_file() != "node_3d.tscn":
		push_error("Open node_3d.tscn before running this script.")
		return
	if MODE not in ["PREVIEW", "APPLY", "RESTORE"]:
		push_error("Unknown MODE.")
		return
	var ready := 0
	var skipped := 0
	var changed := 0
	var groups := 0
	for group_name in DISTANCES:
		var group := root.get_node_or_null(NodePath(group_name))
		if group == null:
			print("GROUP NOT FOUND: ", group_name)
			continue
		groups += 1
		print("GROUP: ", group_name, " | base distance: ", DISTANCES[group_name])
		for child in group.get_children():
			var batch := child as MultiMeshInstance3D
			if batch == null or batch.owner != root:
				skipped += 1
				continue
			if MODE == "RESTORE":
				if batch.has_meta(BACKUP):
					var old: Dictionary = batch.get_meta(BACKUP)
					batch.visibility_range_end = float(old["end"])
					batch.visibility_range_end_margin = float(old["margin"])
					batch.visibility_range_fade_mode = int(old["fade"]) as GeometryInstance3D.VisibilityRangeFadeMode
					batch.remove_meta(BACKUP)
					changed += 1
					print("RESTORE: ", batch.name)
				continue
			if batch.has_meta(BACKUP):
				print("SKIP: ", batch.name, " | already optimized")
				skipped += 1
				continue
			if not batch.is_visible_in_tree() or batch.multimesh == null or batch.multimesh.mesh == null or batch.multimesh.instance_count == 0:
				print("SKIP: ", batch.name, " | empty or hidden")
				skipped += 1
				continue
			if batch.visibility_range_begin != 0.0 or batch.visibility_range_end != 0.0 or not batch.visibility_parent.is_empty():
				print("SKIP: ", batch.name, " | existing visibility settings")
				skipped += 1
				continue
			# Visibility is measured from the batch AABB center, not each object.
			# Pad the distance by the world-space bounding radius for safety.
			var bounds := batch.get_aabb()
			if batch.custom_aabb != AABB():
				bounds = batch.custom_aabb
			var world_bounds: AABB = batch.global_transform * bounds
			if not world_bounds.size.is_finite() or world_bounds.size.length() <= 0.0:
				print("SKIP: ", batch.name, " | invalid AABB")
				skipped += 1
				continue
			var radius := world_bounds.size.length() * 0.5 + maxf(batch.extra_cull_margin, 0.0)
			var target := ceilf(float(DISTANCES[group_name]) + radius + MARGIN)
			print("BATCH: ", batch.name, " | instances: ", batch.multimesh.instance_count,
				" | radius: ", snappedf(radius, 0.1), " | end: ", target)
			ready += 1
			if MODE == "APPLY":
				batch.set_meta(BACKUP, {"end": batch.visibility_range_end,
					"margin": batch.visibility_range_end_margin, "fade": int(batch.visibility_range_fade_mode)})
				batch.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
				batch.visibility_range_end_margin = MARGIN
				batch.visibility_range_end = target
				changed += 1
	print("PLAN | groups: ", groups, " | ready: ", ready, " | skipped: ", skipped)
	if MODE != "PREVIEW":
		if changed > 0:
			EditorInterface.mark_scene_as_unsaved()
		print("DONE | mode: ", MODE, " | changed: ", changed)
