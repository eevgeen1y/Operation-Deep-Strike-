extends Node3D

@export_group("Weapon Roll")
@export var max_roll: float = 8.0
@export var turn_sensitivity: float = 180.0
@export var roll_speed: float = 12.0
@export var return_speed: float = 16.0
@export var roll_direction: float = 1.0

@export_group("Muzzle Light")
@export var flash_energy: float = 1.5
@export var flash_duration: float = 0.035

var flash_peak: float = 0.0

@export_group("Visual Recoil")
@export var kick_distance: float = -0.045
@export var kick_pitch: float = -4.0
@export var kick_variation: float = 0.8
@export var kick_speed: float = 45.0
@export var recovery_speed: float = 14.0
@export var aim_multiplier: float = 0.45

@export_group("Wall Avoidance")
@export var wall_raise_angle: float = 45.0
@export_range(0.0, 0.6, 0.01) var wall_pull_back: float = 0.25
@export var wall_lower: float = 0.08

@export_group("References")
@export var animation_player: AnimationPlayer

var player: CharacterBody3D
var wall_ray: RayCast3D
var base_transform: Transform3D

var previous_yaw: float = 0.0
var current_roll: float = 0.0
var roll_weight: float = 1.0

var recoil_target: Vector3 = Vector3.ZERO
var recoil_current: Vector3 = Vector3.ZERO
var flash_time: float = 0.0


func _ready() -> void:
	base_transform = transform

	var node: Node = get_parent()

	while node != null:
		if node is CharacterBody3D:
			player = node as CharacterBody3D
			break

		node = node.get_parent()

	if player != null:
		previous_yaw = player.global_rotation.y

		wall_ray = player.get_node_or_null(
			"Head/RecoilPivot/Camera3D/WallRay"
		) as RayCast3D

		if wall_ray == null:
			push_warning("WallRay not found")


func get_animation_state() -> StringName:
	if animation_player == null:
		return &""

	var tree := animation_player.get_parent().get_node_or_null(
		"AnimationTree"
	) as AnimationTree

	if tree != null and tree.active:
		var state := tree.get(
			"parameters/playback"
		) as AnimationNodeStateMachinePlayback

		if state != null:
			return state.get_current_node()

	return animation_player.current_animation


func play_visual_shot(aiming: bool) -> void:
	var strength: float = aim_multiplier if aiming else 1.0

	recoil_target = Vector3(
		kick_pitch * randf_range(0.85, 1.15),
		randf_range(-kick_variation, kick_variation),
		kick_distance
	) * strength

	flash_time = flash_duration
	flash_peak = flash_energy * randf_range(0.8, 1.2)


func _process(delta: float) -> void:
	if player == null or delta <= 0.0:
		return

	var anim: StringName = get_animation_state()

	# Наклон при поворотах
	var yaw: float = player.global_rotation.y

	var yaw_delta: float = wrapf(
		yaw - previous_yaw, -PI, PI
	)

	previous_yaw = yaw

	var turn_speed: float = rad_to_deg(yaw_delta) / delta

	var ratio: float = turn_speed / maxf(
		turn_sensitivity, 0.001
	)

	var target_roll: float = max_roll * (
		ratio / sqrt(1.0 + ratio * ratio)
	) * roll_direction

	var allow_roll: bool = anim in [
		&"idle", &"walk", &"run"
	]

	var target_weight: float = 1.0 if allow_roll else 0.0

	roll_weight = lerpf(
		roll_weight,
		target_weight,
		1.0 - exp(-return_speed * delta)
	)

	current_roll = lerpf(
		current_roll,
		target_roll,
		1.0 - exp(-roll_speed * delta)
	)

	# Процедурная отдача
	recoil_current = recoil_current.lerp(
		recoil_target,
		1.0 - exp(-kick_speed * delta)
	)

	recoil_target *= exp(-recovery_speed * delta)

	# Объединяем наклон и отдачу
	var final_roll: float = (
		current_roll * roll_weight + recoil_current.y
	)

	var roll_basis := Basis(
		Vector3.BACK,
		deg_to_rad(final_roll)
	)

	var recoil_basis := Basis(
		Vector3.RIGHT,
		deg_to_rad(recoil_current.x)
	)

	var procedural_transform := Transform3D(
		roll_basis * recoil_basis,
		Vector3(0.0, 0.0, recoil_current.z)
	)

	# Получаем обычное положение оружия
	var final_transform: Transform3D = (
		procedural_transform * base_transform
	)

	# Приближение к стене
	var wall_amount: float = 0.0

	if is_instance_valid(wall_ray):
		wall_amount = clampf(
			float(wall_ray.get("wall_amount")),
			0.0,
			1.0
		)

	# Движение относительно камеры
	var camera: Camera3D = get_viewport().get_camera_3d()
	var parent_3d := get_parent() as Node3D

	if camera != null and parent_3d != null:
		var camera_basis := camera.global_transform.basis.orthonormalized()

		var parent_basis := parent_3d.global_transform.basis
		var inverse_basis := parent_basis.inverse()

		# Направления относительно камеры
		var back := inverse_basis * camera_basis.z
		var up := inverse_basis * camera_basis.y

		# Поднимаем ствол вверх
		var wall_basis := Basis(
			camera_basis.x,
			deg_to_rad(wall_raise_angle * wall_amount)
		)

		final_transform.basis = (
			inverse_basis * wall_basis *
			parent_basis * final_transform.basis
		)

		# Прижимаем оружие к персонажу
		final_transform.origin += (
			back * wall_pull_back * wall_amount
		)

		# Немного опускаем кисти
		final_transform.origin -= (
			up * wall_lower * wall_amount
		)

	transform = final_transform

	# Кратковременное освещение
	flash_time = maxf(flash_time - delta, 0.0)
