extends Node3D

@export_group("Movement Speed")
@export var walk_speed: float = 3.0
@export var run_speed: float = 5.5

@export_group("Body Inertia")
@export var mass_strength: float = 0.0035
@export var mass_limit: float = 0.055
@export var mass_smooth: float = 10.0

var previous_velocity: Vector3 = Vector3.ZERO
var target_mass_offset: Vector3 = Vector3.ZERO
var mass_offset: Vector3 = Vector3.ZERO

@export_group("Walking")
@export var walk_height: float = 0.025
@export var walk_side: float = 0.018
@export var walk_step_length: float = 1.3

@export_group("Running")
@export var run_height: float = 0.055
@export var run_side: float = 0.035
@export var run_step_length: float = 1.65

@export_group("Body Weight")
@export var step_impact: float = 0.018
@export var smooth_speed: float = 20.0
@export var blend_speed: float = 8.0

@export_group("Jump Movement")
@export var air_strength: float = 0.008
@export var air_limit: float = 0.045
@export var air_smooth: float = 12.0

@export_group("Landing Impact")
@export var landing_strength: float = 0.018
@export var landing_limit: float = 0.14
@export var landing_peak_time: float = 0.085
@export var min_landing_speed: float = 2.0

var was_grounded: bool = true
var fall_speed: float = 0.0

var air_target: float = 0.0
var air_offset: float = 0.0

var landing_amplitude: float = 0.0
var landing_elapsed: float = 0.0
var landing_offset: float = 0.0

@export_group("Crouch Movement")
@export var crouch_smooth: float = 10.0
@export var crouch_bob_multiplier: float = 0.45

var crouch_offset: float = 0.0
var crouch_weight: float = 0.0

var player: CharacterBody3D

var base_position: Vector3
var current_offset: Vector3 = Vector3.ZERO

var phase: float = 0.0
var movement_weight: float = 0.0
var sprint_weight: float = 0.0


func _ready() -> void:
	player = get_parent() as CharacterBody3D
	base_position = position


func _process(delta: float) -> void:
	if player == null:
		return

	# Фактическая скорость персонажа
	var real_velocity: Vector3 = player.get_real_velocity()

	var speed: float = Vector2(
		real_velocity.x,
		real_velocity.z
	).length()

	var grounded: bool = player.is_on_floor()

	# Плавное включение покачивания
	var target_weight: float = 0.0

	if grounded and speed > 0.1:
		target_weight = clampf(
			speed / walk_speed,
			0.0,
			1.0
		)

	movement_weight = lerpf(
		movement_weight,
		target_weight,
		1.0 - exp(-blend_speed * delta)
	)

	# Переход между ходьбой и бегом
	var target_sprint: float = clampf(
		(speed - walk_speed) /
		maxf(run_speed - walk_speed, 0.001),
		0.0,
		1.0
	)

	sprint_weight = lerpf(
		sprint_weight,
		target_sprint,
		1.0 - exp(-blend_speed * delta)
	)

	var height: float = lerpf(
		walk_height,
		run_height,
		sprint_weight
	)

	var side: float = lerpf(
		walk_side,
		run_side,
		sprint_weight
	)

	var step_length: float = lerpf(
		walk_step_length,
		run_step_length,
		sprint_weight
	)

	# Частота шагов зависит от скорости
	if grounded and speed > 0.1:
		phase += speed / maxf(step_length, 0.001) * TAU * delta
		phase = fposmod(phase, TAU * 2.0)

	# Контакт ноги с землёй
	var impact: float = pow(
		maxf(cos(phase), 0.0),
		4.0
	) * step_impact

	# Перенос веса между ногами
	var offset_x: float = sin(phase * 0.5) * side

	# Вертикальное движение тела
	var offset_y: float = sin(phase) * height - impact

	# Небольшое движение вперёд и назад
	var offset_z: float = cos(phase) * height * 0.35

	var target_offset := Vector3(
		offset_x,
		offset_y,
		offset_z
	) * movement_weight

	current_offset = current_offset.lerp(
		target_offset,
		1.0 - exp(-smooth_speed * delta)
	)

	mass_offset = mass_offset.lerp(
		target_mass_offset,
		1.0 - exp(-mass_smooth * delta)
	)

	# Плавное изменение высоты головы
	var target_drop: float = player.call("get_crouch_drop")

	var weight: float = 1.0 - exp(-crouch_smooth * delta)

	crouch_offset = lerpf(
		crouch_offset,
		target_drop,
		weight
	)

	var target_crouch_weight: float = (
		1.0 if player.get("crouch_active") else 0.0
	)

	crouch_weight = lerpf(
		crouch_weight,
		target_crouch_weight,
		weight
	)

# В приседе покачивание слабее
	var bob_multiplier: float = lerpf(
		1.0,
		crouch_bob_multiplier,
		crouch_weight
	)

	update_jump_camera(delta)

	position = (
		base_position +
		current_offset * bob_multiplier +
		mass_offset -
		Vector3.UP * crouch_offset +
		Vector3.UP * air_offset +
		Vector3.UP * landing_offset
	)

func _physics_process(delta: float) -> void:
	if player == null or delta <= 0.0:
		return

	var real_velocity := player.get_real_velocity()
	real_velocity.y = 0.0

	var acceleration_vector: Vector3 = (
		real_velocity - previous_velocity
	) / delta

	previous_velocity = real_velocity

	var local_acceleration: Vector3 = (
		player.global_transform.basis.orthonormalized().inverse()
		* acceleration_vector
	)

	target_mass_offset = Vector3.ZERO

	if player.is_on_floor():
		target_mass_offset = (
			-local_acceleration * mass_strength
		).limit_length(mass_limit)
		
	update_jump_physics()

func update_jump_physics() -> void:
	var grounded: bool = player.is_on_floor()

	if not grounded:
		fall_speed = maxf(-player.velocity.y, 0.0)

		# Инерция тела в воздухе
		air_target = clampf(
			-player.velocity.y * air_strength,
			-air_limit,
			air_limit
		)

	else:
		air_target = 0.0

		# Момент контакта с землёй
		if not was_grounded:
			if fall_speed >= min_landing_speed:

				landing_amplitude = minf(
					fall_speed * landing_strength,
					landing_limit
				)

				landing_elapsed = 0.0

		fall_speed = 0.0

	was_grounded = grounded


func update_jump_camera(delta: float) -> void:
	# Плавная инерция в воздухе
	air_offset = lerpf(
		air_offset,
		air_target,
		1.0 - exp(-air_smooth * delta)
	)

	# Проседание при приземлении
	landing_elapsed += delta

	var t: float = landing_elapsed / maxf(
		landing_peak_time, 0.001
	)

	landing_offset = (
		-landing_amplitude *
		t * exp(1.0 - t)
	)
