extends Node3D

@export_group("Weapon Roll")
@export var max_roll: float = 8.0
@export var turn_sensitivity: float = 180.0
@export var roll_speed: float = 12.0
@export var return_speed: float = 7.0

@onready var head: Node3D = $"../.."

var previous_yaw: float = 0.0


func _ready() -> void:
	previous_yaw = head.global_rotation.y


func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	var yaw: float = head.global_rotation.y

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
	)

	var speed: float = roll_speed

	if absf(target_roll) < absf(rotation_degrees.z):
		speed = return_speed

	rotation_degrees.z = lerpf(
		rotation_degrees.z,
		target_roll,
		1.0 - exp(-speed * delta)
	)
