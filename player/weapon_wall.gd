extends RayCast3D

@export var wall_distance: float = 1.4
@export var full_raise_distance: float = 0.4
@export var raise_speed: float = 15.0
@export var return_speed: float = 8.0

var wall_amount: float = 0.0


func _ready() -> void:
	enabled = true

	var node: Node = get_parent()

	while node != null:
		if node is CollisionObject3D:
			add_exception(node)

		node = node.get_parent()


func _physics_process(delta: float) -> void:
	target_position = Vector3(0, 0, -wall_distance)
	force_raycast_update()

	var target: float = 0.0

	if is_colliding():
		var distance = global_position.distance_to(
			get_collision_point()
		)

		target = 1.0 - smoothstep(
			full_raise_distance,
			wall_distance,
			distance
		)

	var speed = raise_speed if target > wall_amount else return_speed

	wall_amount = lerpf(
		wall_amount,
		target,
		1.0 - exp(-speed * delta)
	)
