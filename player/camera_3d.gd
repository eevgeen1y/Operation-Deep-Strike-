extends Camera3D

@export_group("Camera Inertia")
@export var follow_speed: float = 9.0
@export var max_angle: float = 12.0

@onready var head: Node3D = get_parent()

var smooth_rotation: Quaternion


func _ready():
	smooth_rotation = global_basis.get_rotation_quaternion()


func _process(delta):
	var target := head.global_basis.get_rotation_quaternion()

	var weight := 1.0 - exp(-follow_speed * delta)

	smooth_rotation = smooth_rotation.slerp(
		target,
		weight
	).normalized()

	var angle := smooth_rotation.angle_to(target)
	var limit := deg_to_rad(max_angle)

	if angle > limit:
		smooth_rotation = target.slerp(
			smooth_rotation,
			limit / angle
		).normalized()

	global_basis = Basis(smooth_rotation)
