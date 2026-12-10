extends Node

signal ammo_changed(current: int, reserve: int)

@export_group("Gameplay")
@export var shot_range: float = 100.0
@export var fire_interval: float = 0.14

@export_group("Damage")
@export var max_damage: float = 40.0
@export var min_damage: float = 20.0
@export var damage_start_distance: float = 10.0
@export var damage_end_distance: float = 60.0

@export_group("References")
@export var weapon_animation: AnimationTree
@export var visual_recoil: Node3D
@export var shot_origin: Marker3D

@export_group("Hit Detection")
@export_flags_3d_physics var hit_mask: int = 1
@export var debug_shots: bool = true
@export var use_camera_direction: bool = false

@onready var ammo: Node = $MagazineSystem
@onready var tracer_effects: Node3D = get_node_or_null("../TracerEffects") as Node3D
@onready var camera_recoil: Node3D = get_node_or_null("../Head/RecoilPivot") as Node3D
@onready var impact_effects: Node3D = get_node_or_null("../ImpactEffects") as Node3D

var player: CharacterBody3D
var cooldown: float = 0.0
var last_current_ammo: int = -1
var last_reserve_ammo: int = -1

func _ready() -> void:
	player = get_parent() as CharacterBody3D
	ammo.connect("changed", Callable(self, "update_ammo_signal"))
	call_deferred("update_ammo_signal")

func _physics_process(delta: float) -> void:
	if not can_shoot():
		cooldown = maxf(cooldown - delta, 0.0)
		return
	cooldown = maxf(cooldown - delta, 0.0)
	if Input.is_action_pressed("fire") and cooldown <= 0.0:
		shoot()

func can_shoot() -> bool:
	if not is_instance_valid(player) or not is_instance_valid(weapon_animation):
		return false
	if bool(player.get("dead")) or not player.is_physics_processing():
		return false
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or shot_origin == null:
		return false
	if not bool(ammo.call("can_fire")):
		return false
	if not bool(weapon_animation.get("weapon_equipped")):
		return false
	if weapon_animation.get("active_action") != &"" or weapon_animation.get("pending_action") != &"":
		return false
	if Input.is_action_just_pressed("reload") or Input.is_action_just_pressed("unequip") or Input.is_action_just_pressed("check_ammo"):
		return false
	return true

func get_shot_direction() -> Vector3:
	var direction := -shot_origin.global_basis.z.normalized()
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return direction
	var camera_forward := -camera.global_basis.z.normalized()
	if direction.dot(camera_forward) < 0.0:
		direction = -direction
	if not Input.is_action_pressed("aim"):
		return camera_forward if use_camera_direction else direction
	var front := shot_origin.get_node_or_null("../FrontSight") as Marker3D
	if front == null or camera.is_position_behind(front.global_position):
		return direction
	var screen_point := camera.unproject_position(front.global_position)
	var ray_origin := camera.project_ray_origin(screen_point)
	var ray_direction := camera.project_ray_normal(screen_point)
	var aim_point := ray_origin + ray_direction * shot_range
	var query := PhysicsRayQueryParameters3D.create(ray_origin, aim_point, hit_mask, [player.get_rid()])
	var result := player.get_world_3d().direct_space_state.intersect_ray(query)
	if not result.is_empty():
		aim_point = result["position"]
	var aim_direction := aim_point - shot_origin.global_position
	if aim_direction.length_squared() < 0.0001 or aim_direction.dot(camera_forward) <= 0.0:
		return direction
	return aim_direction.normalized()

func shoot() -> void:
	if not can_shoot() or cooldown > 0.0:
		return
	var origin := shot_origin.global_position
	var direction := get_shot_direction()
	var endpoint := origin + direction * shot_range
	var aiming := Input.is_action_pressed("aim")
	if not bool(ammo.call("try_fire")):
		return
	cooldown = fire_interval
	if shot_origin.has_method("play_effect"):
		shot_origin.call("play_effect")
	var details := shot_origin.get_node_or_null("ShotDetails")
	if details != null and details.has_method("play_shot"):
		details.call("play_shot", weapon_animation)
	if visual_recoil != null and visual_recoil.has_method("play_visual_shot"):
		visual_recoil.call("play_visual_shot", aiming)
	get_tree().call_group("bodycam_fx", "add_shot_impulse", 1.0)
	if camera_recoil != null and camera_recoil.has_method("play_recoil"):
		camera_recoil.call("play_recoil", aiming)
	var query := PhysicsRayQueryParameters3D.create(origin, endpoint, hit_mask, [player.get_rid()])
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var result := player.get_world_3d().direct_space_state.intersect_ray(query)
	var tracer_end := endpoint
	if not result.is_empty():
		tracer_end = result["position"]
	if tracer_effects != null and tracer_effects.has_method("play_tracer"):
		tracer_effects.call("play_tracer", origin, tracer_end)
	if not result.is_empty():
		process_hit(result, origin)
	elif debug_shots:
		print("MISS: ", origin, " -> ", endpoint)
	if debug_shots:
		print("MAGAZINE: ", ammo.get("magazine_rounds"), " | CHAMBER: ", ammo.get("chambered"), " | SPARE MAGS: ", ammo.get("spare_magazines"))

func process_hit(result: Dictionary, origin: Vector3) -> void:
	var collider = result["collider"]
	if not is_instance_valid(collider):
		return
	var hit_position: Vector3 = result["position"]
	var hit_normal: Vector3 = result["normal"]
	var distance := origin.distance_to(hit_position)
	var final_damage := calculate_damage(distance)
	if collider.is_in_group("enemies"):
		if impact_effects != null and impact_effects.has_method("play_enemy_impact"):
			impact_effects.call("play_enemy_impact", hit_position, hit_normal)
	if collider.has_method("receive_hit"):
		collider.call("receive_hit", final_damage, hit_position)
	elif collider.has_method("take_damage"):
		collider.call("take_damage", final_damage)
	elif impact_effects != null and impact_effects.has_method("play_impact"):
		impact_effects.call("play_impact", hit_position, hit_normal, collider)
	if debug_shots:
		print("HIT: ", collider.name, " | Distance: ", snappedf(distance, 0.01), " | Damage: ", final_damage)

func calculate_damage(distance: float) -> float:
	var weight := clampf((distance - damage_start_distance) / maxf(damage_end_distance - damage_start_distance, 0.001), 0.0, 1.0)
	return lerpf(max_damage, min_damage, weight)

func update_ammo_signal() -> void:
	var current := int(ammo.call("get_loaded_total"))
	var reserve := int(ammo.call("get_reserve_total"))
	if current == last_current_ammo and reserve == last_reserve_ammo:
		return
	last_current_ammo = current
	last_reserve_ammo = reserve
	ammo_changed.emit(current, reserve)
