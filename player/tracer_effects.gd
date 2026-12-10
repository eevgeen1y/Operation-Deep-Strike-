extends Node3D

@export_group("Tracer")
@export var tracer_enabled: bool = true
@export var tracer_every: int = 3

@export var tracer_length: float = 0.65
@export var tracer_width: float = 0.012
@export var tracer_speed: float = 180.0

@export var tracer_color: Color = Color(
	1.0, 0.8, 0.45
)

@export var tracer_brightness: float = 2.0

var shot_counter: int = 0
var tracer_mesh: BoxMesh


func _ready() -> void:
	var material := StandardMaterial3D.new()

	material.shading_mode = \
		BaseMaterial3D.SHADING_MODE_UNSHADED

	material.albedo_color = tracer_color

	material.emission_enabled = true
	material.emission = tracer_color
	material.emission_energy_multiplier = tracer_brightness

	tracer_mesh = BoxMesh.new()
	tracer_mesh.size = Vector3.ONE
	tracer_mesh.material = material


func play_tracer(
	origin: Vector3,
	endpoint: Vector3
) -> void:

	if not tracer_enabled:
		return

	shot_counter += 1

	# Не каждый выстрел является видимым трассером
	if shot_counter % maxi(tracer_every, 1) != 0:
		return

	var distance: float = origin.distance_to(endpoint)

	if distance < 0.1:
		return

	var direction: Vector3 = (
		endpoint - origin
	).normalized()

	var tracer := MeshInstance3D.new()
	tracer.mesh = tracer_mesh

	tracer.cast_shadow = \
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	get_tree().current_scene.add_child(tracer)

	var up := Vector3.UP

	if absf(direction.dot(up)) > 0.95:
		up = Vector3.RIGHT

	var orientation := Basis.looking_at(direction, up)

	var length: float = minf(
		tracer_length, distance
	)

	var travel: float = distance + length

	var duration: float = clampf(
		travel / maxf(tracer_speed, 0.001),
		0.045,
		0.5
	)

	tracer.hide()

	var tween := tracer.create_tween()

	tween.tween_method(
		update_tracer.bind(
			tracer,
			origin,
			direction,
			orientation,
			distance,
			length
		),
		0.0,
		travel,
		duration
	)

	tween.tween_callback(tracer.queue_free)


func update_tracer(
	progress: float,
	tracer: MeshInstance3D,
	origin: Vector3,
	direction: Vector3,
	orientation: Basis,
	distance: float,
	length: float
) -> void:

	var front: float = minf(progress, distance)

	var tail: float = clampf(
		progress - length,
		0.0,
		distance
	)

	var visible_length: float = front - tail

	if visible_length <= 0.001:
		tracer.hide()
		return

	tracer.show()

	var center: float = (front + tail) * 0.5

	var tracer_basis := Basis(
		orientation.x * tracer_width,
		orientation.y * tracer_width,
		orientation.z * visible_length
	)

	tracer.global_transform = Transform3D(
		tracer_basis,
		origin + direction * center
	)
