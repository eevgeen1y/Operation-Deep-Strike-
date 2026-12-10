extends Node

@export_group("Interaction")
@export var interact_distance: float = 2.5
@export_flags_3d_physics var interact_mask: int = 5

@onready var player: CharacterBody3D = get_parent()
@onready var camera: Camera3D = $"../Head/RecoilPivot/Camera3D"

var active_target: Node = null


func _physics_process(delta: float) -> void:

	if player.get("dead"):
		cancel_interaction()
		return

	if not player.is_physics_processing():
		cancel_interaction()
		return

	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		cancel_interaction()
		return

	if not Input.is_action_pressed("interact"):
		cancel_interaction()
		return

	var target := get_interaction_target()

	if target != active_target:

		cancel_interaction()
		active_target = target

	if not is_instance_valid(active_target):
		return

	# Длительное взаимодействие
	if active_target.has_method("hold_interact"):

		active_target.call(
			"hold_interact",
			player,
			delta
		)

	# Одиночное взаимодействие
	elif Input.is_action_just_pressed("interact"):

		if active_target.has_method("interact"):
			active_target.call("interact", player)


func get_interaction_target() -> Node:

	var origin: Vector3 = camera.global_position

	var direction: Vector3 = (
		-camera.global_transform.basis.z.normalized()
	)

	var endpoint: Vector3 = (
		origin + direction * interact_distance
	)

	var query := PhysicsRayQueryParameters3D.create(
		origin,
		endpoint,
		interact_mask,
		[player.get_rid()]
	)

	query.collide_with_bodies = true
	query.collide_with_areas = false

	var result := player.get_world_3d() \
		.direct_space_state.intersect_ray(query)

	if result.is_empty():
		return null

	var target := result["collider"] as Node

	while target != null:

		if target.has_method("hold_interact"):
			return target

		if target.has_method("interact"):
			return target

		target = target.get_parent()

	return null


func cancel_interaction() -> void:

	if is_instance_valid(active_target):

		if active_target.has_method("hold_cancel"):
			active_target.call("hold_cancel")

	active_target = null
