extends Node

@export var effect_rect: ColorRect
@export var player: CharacterBody3D
@export var camera: Camera3D
@export var flashlight: Node3D

@export_group("Lens Movement")
@export var lens_sway_strength: float = 0.045
@export var lens_response: float = 5.0
@export var lens_limit: float = 0.065
@export var walk_sway: float = 0.012
@export var idle_sway: float = 0.005

@export_group("Motion Blur")
@export var motion_response: float = 10.0
@export var motion_strength: float = 0.65

@export_group("Rolling Shutter")
@export var rolling_strength: float = 0.65

var last_basis: Basis

var lens_state := Vector2.ZERO
var motion_state := Vector2.ZERO

var blur_state: float = 0.0
var rolling_state: float = 0.0

var shot_impulse: float = 0.0
var hit_impulse: float = 0.0

var sway_time: float = 0.0
var initialized: bool = false


func _ready() -> void:

	add_to_group("bodycam_fx")

	# Обновляем эффект после движения камеры
	process_priority = 200


func add_shot_impulse(amount: float = 1.0) -> void:

	shot_impulse = maxf(
		shot_impulse,
		amount
	)


func add_hit_impulse(amount: float = 1.0) -> void:

	hit_impulse = maxf(
		hit_impulse,
		amount
	)


func _process(delta: float) -> void:

	if effect_rect == null or player == null or camera == null:
		return

	var mat := effect_rect.material as ShaderMaterial

	if mat == null:
		return

	var current_basis := camera.global_transform.basis.orthonormalized()

	if not initialized:

		last_basis = current_basis
		initialized = true
		return

	# Реальная скорость поворота камеры
	var relative_basis := (
		last_basis.inverse() * current_basis
	)

	var angular_velocity := (
		relative_basis.get_euler() /
		maxf(delta, 0.001)
	)

	last_basis = current_basis

	angular_velocity = angular_velocity.limit_length(8.0)

	# Движение относительно направления камеры
	var local_velocity := (
		current_basis.inverse() * player.velocity
	)

	var speed := Vector2(
		player.velocity.x,
		player.velocity.z
	).length()

	var movement_weight := clampf(
		speed / 5.5,
		0.0,
		1.0
	)

	sway_time += delta * (
		1.5 + speed * 1.4
	)


	# ---------- LENS MOVEMENT ----------

	# Инерция при поворотах
	var turn_sway := Vector2(
		angular_velocity.y,
		-angular_velocity.x
	) * lens_sway_strength

	# Инерция при перемещении
	var movement_sway := Vector2(
		-local_velocity.x * 0.005,
		local_velocity.z * 0.003
	)

	# Покачивание при ходьбе
	var step_sway := Vector2(
		sin(sway_time),
		cos(sway_time * 2.0) * 0.65
	) * walk_sway * movement_weight

	# Незначительное движение в покое
	var breathing := Vector2(
		sin(sway_time * 0.6),
		cos(sway_time * 0.8)
	) * idle_sway

	# Реакция на выстрелы и попадания
	var impact_sway := Vector2(
		sin(sway_time * 12.0) * hit_impulse * 0.012,
		-shot_impulse * 0.018 -
		hit_impulse * 0.025
	)

	var target_lens := (
		turn_sway +
		movement_sway +
		step_sway +
		breathing +
		impact_sway
	)

	target_lens = target_lens.limit_length(
		lens_limit
	)

	lens_state = lens_state.lerp(
		target_lens,
		1.0 - exp(-lens_response * delta)
	)


	# ---------- MOTION BLUR ----------

	var target_motion := Vector2(
		-angular_velocity.y * 0.35,
		angular_velocity.x * 0.35
	)

	target_motion += Vector2(
		-local_velocity.x * 0.035,
		local_velocity.y * 0.08
	)

	target_motion.y += (
		shot_impulse * 0.2 +
		hit_impulse * 0.3
	)

	target_motion = target_motion.limit_length(1.2)

	motion_state = motion_state.lerp(
		target_motion,
		1.0 - exp(-motion_response * delta)
	)

	var blur_target := clampf(
		angular_velocity.length() * 0.16 +
		speed * 0.018 +
		shot_impulse * 0.30 +
		hit_impulse * 0.45,
		0.0,
		1.0
	) * motion_strength

	blur_state = lerpf(
		blur_state,
		blur_target,
		1.0 - exp(-12.0 * delta)
	)


	# ---------- ROLLING SHUTTER ----------

	var rolling_target := clampf(
		angular_velocity.length() * 0.2 +
		hit_impulse * 0.25,
		0.0,
		1.0
	) * rolling_strength

	rolling_state = lerpf(
		rolling_state,
		rolling_target,
		1.0 - exp(-15.0 * delta)
	)


	# ---------- IMPULSE RECOVERY ----------

	shot_impulse = move_toward(
		shot_impulse,
		0.0,
		delta * 4.5
	)

	hit_impulse = move_toward(
		hit_impulse,
		0.0,
		delta * 2.8
	)


	# ---------- SHADER PARAMETERS ----------

	mat.set_shader_parameter(
		"lens_offset",
		lens_state
	)

	mat.set_shader_parameter(
		"motion_vec",
		motion_state
	)

	mat.set_shader_parameter(
		"motion_blur",
		blur_state
	)

	mat.set_shader_parameter(
		"rolling_shutter",
		rolling_state
	)
