extends Node3D

@export_group("Single Shot")
@export var kick_pitch: float = 2.0
@export var kick_yaw: float = 0.45
@export var kick_roll: float = 0.35
@export var shot_pushback: float = 0.012

@export_group("Automatic Recoil")
@export var climb_per_shot: float = 0.65
@export var max_climb: float = 11.0
@export var side_per_shot: float = 0.35
@export var max_side: float = 2.5
@export var burst_delay: float = 0.2

@export_group("Smoothing")
@export var kick_speed: float = 65.0
@export var kick_recovery: float = 12.0
@export var climb_speed: float = 18.0
@export var climb_recovery: float = 4.0

@export_group("Aiming")
@export var aim_multiplier: float = 0.65

@export_group("Walking")
@export var walk_pitch: float = 1.1
@export var walk_yaw: float = 0.45
@export var walk_roll: float = 1.4
@export var walk_step_length: float = 0.75
@export var walk_impact: float = 0.65

@export_group("Running")
@export var run_pitch: float = 2.5
@export var run_yaw: float = 0.9
@export var run_roll: float = 3.2
@export var run_step_length: float = 1.0
@export var run_impact: float = 1.8

@export_group("Movement")
@export var movement_smooth: float = 8.0
@export var crouch_multiplier: float = 0.45

@export_group("Damage Reaction")
@export var damage_pitch: float = 3.5
@export var damage_yaw: float = 2.0
@export var damage_roll: float = 3.0
@export var damage_speed: float = 35.0
@export var damage_recovery: float = 8.0

@export_group("Low Health Instability")
@export var instability_pitch: float = 3.0
@export var instability_yaw: float = 1.5
@export var instability_roll: float = 4.0
@export var instability_frequency: float = 2.5
@export var instability_smooth: float = 5.0

@export_group("Injured Movement")
@export var injured_run_sway: float = 1.8
@export var injured_side_offset: float = 0.045
@export var injured_vertical_offset: float = 0.025
@export var injured_forward_offset: float = 0.015
@export var stagger_strength: float = 2.5


@onready var player: CharacterBody3D = (
	get_parent().get_parent() as CharacterBody3D
)

@onready var base_position: Vector3 = position

var kick_target := Vector3.ZERO
var kick_current := Vector3.ZERO

var climb_target := Vector3.ZERO
var climb_current := Vector3.ZERO

var damage_target := Vector3.ZERO
var damage_current := Vector3.ZERO

var instability_current := Vector3.ZERO
var instability_position := Vector3.ZERO

var movement_current := Vector3.ZERO

var health_ratio: float = 1.0
var injury_weight: float = 0.0
var movement_weight: float = 0.0

var locomotion_weight: float = 0.0
var run_weight: float = 0.0
var step_phase: float = 0.0

var time: float = 0.0

var shot_timer: float = 0.0
var burst_shots: int = 0


func _ready() -> void:
	process_priority = 0


# ---------- WEAPON RECOIL ----------

func play_recoil(aiming: bool) -> void:

	var multiplier: float = 1.0

	if aiming:
		multiplier = aim_multiplier

	if shot_timer <= 0.0:
		burst_shots = 0

	burst_shots += 1
	shot_timer = burst_delay

	# Резкий толчок при выстреле
	kick_target += Vector3(
		kick_pitch,
		randf_range(-kick_yaw, kick_yaw),
		randf_range(-kick_roll, kick_roll)
	) * multiplier

	kick_target = kick_target.limit_length(7.0)

	# Накопительная отдача
	if burst_shots > 1:

		climb_target.x += (
			climb_per_shot * multiplier
		)

		climb_target.y += (
			randf_range(
				-side_per_shot,
				side_per_shot
			) * multiplier
		)

		climb_target.x = clampf(
			climb_target.x,
			0.0,
			max_climb * multiplier
		)

		climb_target.y = clampf(
			climb_target.y,
			-max_side,
			max_side
		)


# ---------- HEALTH ----------

func set_health_ratio(value: float) -> void:
	health_ratio = clampf(value, 0.0, 1.0)


# ---------- DAMAGE REACTION ----------

func play_damage(damage_ratio: float) -> void:

	var strength: float = clampf(
		damage_ratio / 0.15,
		0.3,
		2.0
	)

	damage_target += Vector3(
		-damage_pitch,
		randf_range(-damage_yaw, damage_yaw),
		randf_range(-damage_roll, damage_roll)
	) * strength

	damage_target = damage_target.limit_length(12.0)


# ---------- MAIN PROCESS ----------

func _process(delta: float) -> void:

	time += delta

	update_movement(delta)
	update_weapon_recoil(delta)
	update_damage_reaction(delta)
	update_instability(delta)

	# Все эффекты складываются
	rotation_degrees = (
		movement_current +
		kick_current +
		climb_current +
		damage_current +
		instability_current
	)

	# Физический толчок камеры назад
	var recoil_position := Vector3(
		0.0,
		0.0,
		maxf(kick_current.x, 0.0) * shot_pushback
	)

	position = (
		base_position +
		instability_position +
		recoil_position
	)


# ---------- WALKING AND RUNNING ----------

func update_movement(delta: float) -> void:

	var speed: float = 0.0
	var grounded: bool = false
	var running: bool = false
	var crouching: bool = false

	if is_instance_valid(player):

		if player.is_physics_processing() and health_ratio > 0.0:

			var real_velocity := player.get_real_velocity()

			speed = Vector2(
				real_velocity.x,
				real_velocity.z
			).length()

			grounded = player.is_on_floor()

			crouching = player.get("crouch_active") == true

			running = (
				bool(player.call("is_sprint_active"))
				and grounded
				and speed > 0.3
			)

	var target_weight: float = 0.0

	if grounded:
		target_weight = smoothstep(
			0.1,
			2.5,
			speed
		)

	locomotion_weight = lerpf(
		locomotion_weight,
		target_weight,
		1.0 - exp(-movement_smooth * delta)
	)

	var target_run: float = 1.0 if running else 0.0

	run_weight = lerpf(
		run_weight,
		target_run,
		1.0 - exp(-movement_smooth * delta)
	)

	var step_length: float = lerpf(
		walk_step_length,
		run_step_length,
		run_weight
	)

	# Частота шагов зависит от реальной скорости
	if grounded and speed > 0.05:

		step_phase += (
			speed /
			maxf(step_length, 0.01) *
			TAU *
			delta
		)

		step_phase = fposmod(
			step_phase,
			TAU * 2.0
		)

	var pitch_strength: float = lerpf(
		walk_pitch,
		run_pitch,
		run_weight
	)

	var yaw_strength: float = lerpf(
		walk_yaw,
		run_yaw,
		run_weight
	)

	var roll_strength: float = lerpf(
		walk_roll,
		run_roll,
		run_weight
	)

	var impact_strength: float = lerpf(
		walk_impact,
		run_impact,
		run_weight
	)

	# Короткий толчок при каждом шаге
	var step_impact: float = pow(
		maxf(cos(step_phase), 0.0),
		8.0
	)

	var pitch: float = (
		sin(step_phase) * pitch_strength -
		step_impact * impact_strength
	)

	# Попеременный наклон на левую и правую ногу
	var roll: float = (
		sin(step_phase * 0.5) *
		roll_strength
	)

	var yaw: float = (
		cos(step_phase * 0.5) *
		yaw_strength
	)

	var stance_multiplier: float = (
		crouch_multiplier if crouching else 1.0
	)

	movement_current = Vector3(
		pitch,
		yaw,
		roll
	) * locomotion_weight * stance_multiplier


# ---------- WEAPON RECOIL UPDATE ----------

func update_weapon_recoil(delta: float) -> void:

	shot_timer = maxf(
		shot_timer - delta,
		0.0
	)

	kick_current = kick_current.lerp(
		kick_target,
		1.0 - exp(-kick_speed * delta)
	)

	kick_target = kick_target.lerp(
		Vector3.ZERO,
		1.0 - exp(-kick_recovery * delta)
	)

	if shot_timer <= 0.0:

		burst_shots = 0

		climb_target = climb_target.lerp(
			Vector3.ZERO,
			1.0 - exp(-climb_recovery * delta)
		)

	climb_current = climb_current.lerp(
		climb_target,
		1.0 - exp(-climb_speed * delta)
	)


# ---------- DAMAGE UPDATE ----------

func update_damage_reaction(delta: float) -> void:

	damage_current = damage_current.lerp(
		damage_target,
		1.0 - exp(-damage_speed * delta)
	)

	damage_target = damage_target.lerp(
		Vector3.ZERO,
		1.0 - exp(-damage_recovery * delta)
	)


# ---------- LOW HEALTH CAMERA ----------

func update_instability(delta: float) -> void:

	var target_weight: float = pow(
		1.0 - health_ratio,
		1.4
	)

	if health_ratio <= 0.0:
		target_weight = 0.0

	injury_weight = lerpf(
		injury_weight,
		target_weight,
		1.0 - exp(-instability_smooth * delta)
	)

	var speed: float = 0.0

	if is_instance_valid(player):

		if player.is_physics_processing():

			var real_velocity := player.get_real_velocity()

			speed = Vector2(
				real_velocity.x,
				real_velocity.z
			).length()

	var target_movement: float = smoothstep(
		0.3,
		3.3,
		speed
	)

	movement_weight = lerpf(
		movement_weight,
		target_movement,
		1.0 - exp(-movement_smooth * delta)
	)

	var movement_multiplier: float = lerpf(
		1.0,
		injured_run_sway,
		movement_weight
	)

	var t: float = time * instability_frequency

	var pitch: float = (
		sin(t) * 0.65 +
		sin(t * 3.7) * 0.35
	)

	var yaw: float = (
		sin(t * 0.7) * 0.7 +
		sin(t * 4.1) * 0.3
	)

	var roll: float = (
		sin(t * 0.85) * 0.8 +
		sin(t * 3.2) * 0.2
	)

	instability_current = Vector3(
		pitch * instability_pitch,
		yaw * instability_yaw,
		roll * instability_roll
	) * injury_weight * movement_multiplier

	# Нерегулярная потеря равновесия
	var stagger: float = (
		sin(time * 4.3) * 0.65 +
		sin(time * 7.7) * 0.35
	)

	instability_current.z += (
		stagger *
		stagger_strength *
		movement_weight *
		injury_weight
	)

	instability_current.x += (
		sin(time * 5.3) *
		stagger_strength *
		0.4 *
		movement_weight *
		injury_weight
	)

	instability_position = Vector3(

		sin(t * 0.85) *
		injured_side_offset,

		sin(t * 1.7) *
		injured_vertical_offset,

		sin(t * 0.65) *
		injured_forward_offset

	) * injury_weight * movement_multiplier
