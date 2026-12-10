extends Node3D

@export_group("Adaptive Sway")
@export var follow_speed: float = 10.0
@export var soft_angle: float = 12.0

@export_group("Weapon Injury Sway")
@export var weapon_injury_enabled: bool = false
@export var injury_rotation_strength: float = 0.75
@export var injury_position_strength: float = 0.85
@export var injury_smooth: float = 7.0

@onready var head: Node3D = get_parent()

@onready var base_position: Vector3 = position

var smooth_rotation: Quaternion

var injury_rotation := Vector3.ZERO
var injury_position := Vector3.ZERO


func _ready() -> void:

	smooth_rotation = (
		global_basis.get_rotation_quaternion()
	)

	process_priority = 10


func _process(delta: float) -> void:

	# Основная инерция камеры и оружия
	var target := (
		head.global_basis.get_rotation_quaternion()
	)

	var dot := absf(
		smooth_rotation.dot(target)
	)

	var angle := rad_to_deg(
		2.0 * acos(
			clampf(dot, 0.0, 1.0)
		)
	)

	var ratio := angle / maxf(
		soft_angle,
		0.001
	)

	var adaptive_speed := (
		follow_speed *
		sqrt(1.0 + ratio * ratio)
	)

	var weight := (
		1.0 - exp(-adaptive_speed * delta)
	)

	smooth_rotation = smooth_rotation.slerp(
		target,
		weight
	).normalized()

	var result_basis := Basis(
		smooth_rotation
	)

	# Дополнительная нестабильность рук
	if weapon_injury_enabled:

		update_weapon_injury(delta)

		var injury_basis := Basis.from_euler(
			injury_rotation * (PI / 180.0)
		)

		result_basis = (
			result_basis * injury_basis
		)

		position = (
			base_position +
			injury_position
		)

	global_basis = result_basis


# ---------- WEAPON INJURY ----------

func update_weapon_injury(delta: float) -> void:

	var camera_injury: Vector3 = (
		head.get("instability_current")
	)

	var camera_position: Vector3 = (
		head.get("instability_position")
	)

	var target_rotation := (
		camera_injury *
		injury_rotation_strength
	)

	var target_position := (
		camera_position *
		injury_position_strength
	)

	var weight := (
		1.0 - exp(-injury_smooth * delta)
	)

	injury_rotation = injury_rotation.lerp(
		target_rotation,
		weight
	)

	injury_position = injury_position.lerp(
		target_position,
		weight
	)
