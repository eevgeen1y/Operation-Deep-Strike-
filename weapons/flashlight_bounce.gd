extends Node3D

@export_group("Volumetric Light")
@export var volume_intensity: float = 0.008
@export var volume_width: float = 0.125

@export_group("Reflected Light")
@export var reflected_energy: float = 2.0
@export var reflected_range: float = 8.0
@export var reflected_distance: float = 30.0
@export var surface_offset: float = 0.1
@export var smooth_speed: float = 10.0

@onready var beam: SpotLight3D = $Beam
@onready var volume: MeshInstance3D = $VolumetricBeam
@onready var ray: RayCast3D = $BounceRay
@onready var bounce: OmniLight3D = $BounceLight

var current_energy: float = 0.0
var last_hit: Vector3 = Vector3.ZERO
var had_hit: bool = false


func _ready() -> void:
	setup_volume()
	setup_bounce()


func setup_volume() -> void:
	var box := BoxMesh.new()

	box.size = Vector3(9.0, 9.0, 30.0)

	volume.mesh = box
	volume.position = Vector3(0.0, 0.0, -15.0)
	volume.rotation = Vector3.ZERO
	volume.scale = Vector3.ONE

	volume.cast_shadow = \
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var material := volume.material_override as ShaderMaterial

	if material != null:
		material = material.duplicate() as ShaderMaterial
		volume.material_override = material

		material.set_shader_parameter(
			"intensity", volume_intensity
		)

		material.set_shader_parameter(
			"beam_width", volume_width
		)

	volume.show()


func setup_bounce() -> void:
	ray.position = Vector3.ZERO
	ray.rotation = Vector3.ZERO
	ray.target_position = Vector3(0, 0, -reflected_distance)

	ray.collide_with_bodies = true
	ray.collide_with_areas = false
	ray.enabled = false

	bounce.light_color = beam.light_color
	bounce.light_energy = 0.0
	bounce.light_specular = 0.6
	bounce.light_indirect_energy = 0.0
	bounce.light_cull_mask = 0xFFFFFFFF

	bounce.omni_range = reflected_range
	bounce.omni_attenuation = 0.5
	bounce.shadow_enabled = false

	bounce.top_level = true
	bounce.hide()

	var node: Node = get_parent()

	while node != null:
		if node is CollisionObject3D:
			ray.add_exception(node)

		node = node.get_parent()

func _physics_process(delta: float) -> void:
	if not beam.is_visible_in_tree():
		reset_bounce()
		return

	ray.global_transform = beam.global_transform

	var origin = beam.global_position
	var forward = -beam.global_transform.basis.z.normalized()
	var endpoint = origin + forward * reflected_distance

	ray.target_position = ray.to_local(endpoint)
	ray.force_raycast_update()

	if not ray.is_colliding():
		reset_bounce()
		return

	var hit = ray.get_collision_point()
	var normal = ray.get_collision_normal()
	var distance = origin.distance_to(hit)

	var offset = minf(surface_offset, distance * 0.25)

	bounce.global_position = hit + normal * offset

	var attenuation = 1.0 / (
		1.0 + distance * distance * 0.08
	)

	var incidence = clampf(
		normal.dot(-forward), 0.1, 1.0
	)

	var target_energy = (
		reflected_energy * attenuation * incidence
	)

	current_energy = lerpf(
		current_energy,
		target_energy,
		1.0 - exp(-smooth_speed * delta)
	)

	bounce.light_energy = current_energy
	bounce.show()


func reset_bounce() -> void:
	current_energy = 0.0
	had_hit = false

	bounce.light_energy = 0.0
	bounce.hide()
