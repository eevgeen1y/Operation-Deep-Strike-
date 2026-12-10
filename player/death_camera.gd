extends Node

@export_group("Loss of Balance")
@export var stumble_duration: float = 0.18
@export var stumble_drop: float = 0.12

@export_group("Fall")
@export var fall_duration: float = 0.55
@export var fall_distance: float = 0.45
@export var ground_height: float = 0.18
@export var fall_roll: float = 82.0
@export var fall_pitch: float = -18.0
@export var fall_yaw: float = 22.0

@export_group("Ground Impact")
@export var bounce_height: float = 0.065
@export var impact_rotation: float = 7.0
@export var settle_duration: float = 0.32

@export_group("Collision")
@export_flags_3d_physics var ground_mask: int = 1
@export var camera_radius: float = 0.12

@onready var player: CharacterBody3D = get_parent()
@onready var camera: Camera3D = $"../Head/RecoilPivot/Camera3D"
@onready var weapon_sway: Node3D = $"../Head/RecoilPivot/WeaponSway"

var started: bool = false
var initialized: bool = false

var elapsed: float = 0.0
var side: float = 1.0

var start_pose: Transform3D
var stumble_pose: Transform3D
var ground_pose: Transform3D

var collision_shape := SphereShape3D.new()


func _ready() -> void:
	set_physics_process(false)


func play_death() -> void:

	if started:
		return

	started = true
	set_physics_process(true)


# ---------- DEATH INITIALIZATION ----------

func start_fall() -> void:

	start_pose = camera.global_transform

	start_pose.basis = (
		start_pose.basis.orthonormalized()
	)

	# Отключаем обычное покачивание камеры
	camera.set_process(false)
	camera.set_physics_process(false)

	camera.top_level = true
	camera.global_transform = start_pose

	collision_shape.radius = camera_radius

	side = -1.0 if randf() < 0.5 else 1.0

	var right: Vector3 = start_pose.basis.x
	right.y = 0.0
	right = right.normalized()

	var forward: Vector3 = -start_pose.basis.z
	forward.y = 0.0

	if forward.length() < 0.01:
		forward = -player.global_transform.basis.z

	forward = forward.normalized()

	# Проверяем свободное пространство сбоку
	var desired_position: Vector3 = (
		start_pose.origin +
		right * side * fall_distance -
		forward * 0.1
	)

	var free_position: Vector3 = safe_move(
		start_pose.origin,
		desired_position
	)

	# Если рядом стена, пробуем другую сторону
	if free_position.distance_to(start_pose.origin) < 0.15:

		side = -side

		desired_position = (
			start_pose.origin +
			right * side * fall_distance -
			forward * 0.1
		)

		free_position = safe_move(
			start_pose.origin,
			desired_position
		)

	# Потеря равновесия
	stumble_pose = Transform3D(
		start_pose.basis * Basis.from_euler(
			Vector3(
				deg_to_rad(-7.0),
				deg_to_rad(5.0 * side),
				deg_to_rad(-15.0 * side)
			)
		),
		start_pose.origin +
		right * side * 0.06 -
		Vector3.UP * stumble_drop
	)

	# Конечное положение камеры на полу
	var ground_position: Vector3 = get_ground_position(
		free_position
	)

	var horizontal_basis := Basis.looking_at(
		forward,
		Vector3.UP
	)

	var ground_basis: Basis = (
		horizontal_basis *
		Basis.from_euler(
			Vector3(
				deg_to_rad(fall_pitch),
				deg_to_rad(fall_yaw * side),
				deg_to_rad(-fall_roll * side)
			)
		)
	)

	ground_pose = Transform3D(
		ground_basis,
		ground_position
	)

	lower_weapon()

	initialized = true


# ---------- DEATH UPDATE ----------

func _physics_process(delta: float) -> void:

	if not initialized:
		start_fall()

	elapsed += delta

	var desired: Transform3D

	var fall_end: float = (
		stumble_duration + fall_duration
	)

	var death_end: float = (
		fall_end + settle_duration
	)

	# 1. Потеря равновесия
	if elapsed < stumble_duration:

		var t: float = clampf(
			elapsed / maxf(stumble_duration, 0.001),
			0.0,
			1.0
		)

		t = smoothstep(0.0, 1.0, t)

		desired = start_pose.interpolate_with(
			stumble_pose,
			t
		)

	# 2. Падение с ускорением
	elif elapsed < fall_end:

		var t: float = clampf(
			(elapsed - stumble_duration) /
			maxf(fall_duration, 0.001),
			0.0,
			1.0
		)

		desired = stumble_pose.interpolate_with(
			ground_pose,
			t * t
		)

	# 3. Удар об пол и затухание
	elif elapsed < death_end:

		var t: float = clampf(
			(elapsed - fall_end) /
			maxf(settle_duration, 0.001),
			0.0,
			1.0
		)

		desired = get_impact_pose(t)

	# 4. Камера лежит неподвижно
	else:

		apply_camera_pose(ground_pose)

		set_physics_process(false)

		return

	apply_camera_pose(desired)


# ---------- GROUND IMPACT ----------

func get_impact_pose(t: float) -> Transform3D:

	var result: Transform3D = ground_pose

	var damping: float = (
		exp(-4.5 * t) * (1.0 - t)
	)

	# Маленький отскок камеры
	var bounce: float = (
		absf(sin(t * TAU)) *
		bounce_height *
		damping
	)

	result.origin.y += bounce

	# Затухающая вибрация после удара
	var rotation_offset := Vector3(
		sin(t * TAU * 3.0),
		sin(t * TAU * 2.0) * 0.35,
		sin(t * TAU * 2.5) * side
	)

	rotation_offset *= (
		deg_to_rad(impact_rotation) *
		damping
	)

	result.basis *= Basis.from_euler(
		rotation_offset
	)

	return result


# ---------- CAMERA COLLISION ----------

func apply_camera_pose(pose: Transform3D) -> void:

	var safe_position: Vector3 = safe_move(
		camera.global_position,
		pose.origin
	)

	camera.global_transform = Transform3D(
		pose.basis,
		safe_position
	)


func safe_move(
	start: Vector3,
	target: Vector3
) -> Vector3:

	var motion: Vector3 = target - start

	if motion.length_squared() < 0.000001:
		return start

	var query := PhysicsShapeQueryParameters3D.new()

	query.shape = collision_shape

	query.transform = Transform3D(
		Basis.IDENTITY,
		start
	)

	query.motion = motion
	query.collision_mask = ground_mask
	query.exclude = [player.get_rid()]
	query.collide_with_bodies = true
	query.collide_with_areas = false

	var result := player.get_world_3d() \
		.direct_space_state.cast_motion(query)

	if result.size() < 2:
		return start

	var safe_fraction: float = result[0]

	if safe_fraction >= 1.0:
		return target

	return start + motion * maxf(
		safe_fraction - 0.01,
		0.0
	)


func get_ground_position(origin: Vector3) -> Vector3:

	var query := PhysicsRayQueryParameters3D.create(
		origin,
		origin + Vector3.DOWN * 4.0,
		ground_mask,
		[player.get_rid()]
	)

	query.collide_with_bodies = true
	query.collide_with_areas = false

	var result := player.get_world_3d() \
		.direct_space_state.intersect_ray(query)

	if result.is_empty():
		return origin + Vector3.DOWN * 0.35

	var ground: Vector3 = result["position"]

	var target: Vector3 = origin

	target.y = minf(
		origin.y,
		ground.y + maxf(
			ground_height,
			camera_radius + 0.02
		)
	)

	return target


# ---------- WEAPON DROP ----------

func lower_weapon() -> void:

	weapon_sway.set_process(false)
	weapon_sway.set_physics_process(false)

	var tween := create_tween()
	tween.set_parallel(true)

	tween.tween_property(
		weapon_sway,
		"position:y",
		weapon_sway.position.y - 0.65,
		0.35
	).set_trans(
		Tween.TRANS_QUAD
	).set_ease(
		Tween.EASE_IN
	)

	tween.tween_property(
		weapon_sway,
		"rotation_degrees:x",
		weapon_sway.rotation_degrees.x - 30.0,
		0.35
	)

	tween.chain().tween_callback(
		weapon_sway.hide
	)
