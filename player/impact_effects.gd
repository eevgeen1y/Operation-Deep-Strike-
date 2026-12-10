extends Node3D

@export_group("Impact Marks")
@export var max_marks: int = 100
@export var mark_size: float = 0.085
@export var mark_offset: float = 0.012
@export var debug_marks: bool = false

@export_group("Enemy Impact")
@export var blood_amount: int = 8
@export var blood_lifetime: float = 0.35
@export var blood_size: float = 0.07

var blood_mesh: QuadMesh

@export_group("Particles")
@export var dust_amount: int = 12
@export var spark_amount: int = 12
@export var dust_lifetime: float = 0.7
@export var spark_lifetime: float = 0.4

@export_group("Debug")
@export var debug_materials: bool = true

var marks: Array[MeshInstance3D] = []

var mark_texture: ImageTexture
var dust_texture: ImageTexture

var mark_material: StandardMaterial3D

var mark_mesh: QuadMesh
var dust_mesh: QuadMesh
var spark_mesh: BoxMesh


func _ready() -> void:
	mark_texture = create_texture(false)
	dust_texture = create_texture(true)

	setup_marks()
	setup_particle_meshes()
	setup_blood()


func setup_marks() -> void:
	mark_material = StandardMaterial3D.new()

	mark_material.transparency = \
		BaseMaterial3D.TRANSPARENCY_ALPHA

	mark_material.cull_mode = \
		BaseMaterial3D.CULL_DISABLED

	mark_material.roughness = 1.0
	mark_material.metallic = 0.0
	mark_material.metallic_specular = 0.0

	if debug_marks:
		mark_material.albedo_color = Color.MAGENTA

		mark_material.shading_mode = \
			BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mark_material.albedo_texture = mark_texture

	mark_mesh = QuadMesh.new()
	mark_mesh.size = Vector2.ONE
	mark_mesh.material = mark_material


func create_texture(is_dust: bool) -> ImageTexture:
	var resolution: int = 64

	var img := Image.create(
		resolution, resolution,
		false, Image.FORMAT_RGBA8
	)

	var noise := FastNoiseLite.new()
	noise.seed = randi()
	noise.frequency = 0.15

	for y in range(resolution):
		for x in range(resolution):

			var p := Vector2(x, y) / 63.0
			p = p * 2.0 - Vector2.ONE

			var r: float = p.length()
			var n: float = noise.get_noise_2d(x, y)

			var pixel: Color

			if is_dust:
				var alpha: float = (
					1.0 - smoothstep(0.05, 0.95, r)
				) * clampf(0.75 + n, 0.0, 1.0)

				pixel = Color(
					0.7, 0.68, 0.64, alpha
				)

			else:
				var edge: float = 0.65 + n * 0.22

				var alpha: float = 1.0 - smoothstep(
					edge * 0.65, edge, r
				)

				var shade: float = lerpf(
					0.035,
					0.32,
					smoothstep(0.2, 0.75, r)
				)

				pixel = Color(
					shade, shade, shade, alpha
				)

			img.set_pixel(x, y, pixel)

	return ImageTexture.create_from_image(img)


func setup_particle_meshes() -> void:

	# Материал пыли
	var dust_material := StandardMaterial3D.new()

	dust_material.albedo_texture = dust_texture

	dust_material.transparency = \
		BaseMaterial3D.TRANSPARENCY_ALPHA

	dust_material.billboard_mode = \
		BaseMaterial3D.BILLBOARD_ENABLED

	dust_material.shading_mode = \
		BaseMaterial3D.SHADING_MODE_UNSHADED

	dust_material.cull_mode = \
		BaseMaterial3D.CULL_DISABLED

	dust_material.vertex_color_use_as_albedo = true
	dust_material.roughness = 1.0

	dust_mesh = QuadMesh.new()
	dust_mesh.size = Vector2(0.18, 0.18)
	dust_mesh.material = dust_material

	# Материал искр
	var spark_material := StandardMaterial3D.new()

	spark_material.shading_mode = \
		BaseMaterial3D.SHADING_MODE_UNSHADED

	spark_material.transparency = \
		BaseMaterial3D.TRANSPARENCY_ALPHA

	spark_material.vertex_color_use_as_albedo = true
	spark_material.albedo_color = Color.WHITE

	spark_material.cull_mode = \
		BaseMaterial3D.CULL_DISABLED

	# Тонкие вытянутые частицы
	spark_mesh = BoxMesh.new()
	spark_mesh.size = Vector3(0.002, 0.055, 0.002)
	spark_mesh.material = spark_material


# Поиск группы поверхности
func get_surface_type(collider: Node) -> String:

	var object: Node = collider

	while object != null:

		if object.is_in_group("metal"):
			return "metal"

		if object.is_in_group("concrete"):
			return "concrete"

		if object.is_in_group("wood"):
			return "wood"

		object = object.get_parent()

	return "unknown"


# Обработка попадания
func play_impact(
	hit_position: Vector3,
	normal: Vector3,
	collider: Node
) -> void:

	if normal.length_squared() < 0.001:
		return

	normal = normal.normalized()

	spawn_mark(hit_position, normal)

	var surface: String = get_surface_type(collider)

	if debug_materials:
		print(
			"IMPACT: ", collider.name,
			" | MATERIAL: ", surface,
			" | GROUPS: ", collider.get_groups()
		)

	match surface:

		"metal":
			spawn_particles(
				hit_position, normal, true
			)

		"concrete":
			spawn_particles(
				hit_position, normal, false
			)

		"wood":
			spawn_particles(
				hit_position, normal, false, true
			)


# Создание следа попадания
func spawn_mark(
	hit_position: Vector3,
	normal: Vector3
) -> void:

	var mark := MeshInstance3D.new()

	var size: float = mark_size * randf_range(
		0.85, 1.15
	)

	mark.mesh = mark_mesh

	mark.cast_shadow = \
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	get_tree().current_scene.add_child(mark)

	var reference := Vector3.UP

	if absf(normal.dot(reference)) > 0.95:
		reference = Vector3.RIGHT

	var right := reference.cross(normal).normalized()
	var up := normal.cross(right).normalized()

	var orientation := Basis(right, up, normal)

	orientation = orientation.rotated(
		normal,
		randf_range(0.0, TAU)
	)

	var offset: float = (
		mark_offset + randf_range(0.0, 0.001)
	)

	mark.global_transform = Transform3D(
		orientation.scaled(Vector3.ONE * size),
		hit_position + normal * offset
	)

	marks.append(mark)

	if debug_marks:
		print("MARK CREATED: ", marks.size())

	while marks.size() > max_marks:
		var oldest = marks.pop_front()

		if is_instance_valid(oldest):
			oldest.queue_free()


# Создание частиц
func spawn_particles(
	hit_position: Vector3,
	normal: Vector3,
	is_metal: bool,
	is_wood: bool = false
) -> void:

	var particles := CPUParticles3D.new()

	particles.emitting = false
	particles.one_shot = true
	particles.explosiveness = 1.0

	particles.local_coords = false
	particles.direction = normal
	particles.spread = 45.0

	particles.cast_shadow = \
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if is_metal:

		particles.mesh = spark_mesh
		particles.amount = spark_amount
		particles.lifetime = spark_lifetime
		particles.lifetime_randomness = 0.65

		particles.spread = 65.0

		particles.initial_velocity_min = 1.5
		particles.initial_velocity_max = 5.0

		particles.gravity = Vector3(0, -9.8, 0)

		particles.damping_min = 1.0
		particles.damping_max = 3.0

		# Ориентация искр вдоль движения
		particles.particle_flag_align_y = true

		particles.scale_amount_min = 0.35
		particles.scale_amount_max = 1.4

		# Остывание искр
		var spark_gradient := Gradient.new()

		spark_gradient.offsets = PackedFloat32Array([
			0.0, 0.15, 0.45, 0.8, 1.0
		])

		spark_gradient.colors = PackedColorArray([
			Color(1.0, 1.0, 0.95, 1.0),
			Color(1.0, 0.85, 0.45, 1.0),
			Color(1.0, 0.45, 0.08, 0.8),
			Color(0.6, 0.12, 0.02, 0.3),
			Color(0.2, 0.02, 0.0, 0.0)
		])

		particles.color_ramp = spark_gradient

		# Уменьшение при затухании
		var shrink := Curve.new()

		shrink.add_point(Vector2(0.0, 1.0))
		shrink.add_point(Vector2(0.3, 0.8))
		shrink.add_point(Vector2(0.7, 0.3))
		shrink.add_point(Vector2(1.0, 0.0))

		particles.scale_amount_curve = shrink

	else:

		# Пыль
		particles.mesh = dust_mesh
		particles.amount = dust_amount
		particles.lifetime = dust_lifetime

		particles.initial_velocity_min = 0.4
		particles.initial_velocity_max = 1.5

		particles.gravity = Vector3(0, 0.2, 0)

		particles.scale_amount_min = 0.6
		particles.scale_amount_max = 1.5

		var fade := Gradient.new()

		if is_wood:
			fade.set_color(
				0, Color(0.75, 0.48, 0.25, 0.75)
			)

			fade.set_color(
				1, Color(0.75, 0.48, 0.25, 0.0)
			)

		else:
			fade.set_color(
				0, Color(1, 1, 1, 0.65)
			)

			fade.set_color(
				1, Color(1, 1, 1, 0.0)
			)

		particles.color_ramp = fade

	get_tree().current_scene.add_child(particles)

	particles.global_transform = Transform3D(
		Basis.IDENTITY,
		hit_position + normal * 0.05
	)

	particles.finished.connect(particles.queue_free)

	particles.restart()
	particles.emitting = true

	if debug_materials:
		print("PARTICLES STARTED: ", particles.amount)

func setup_blood() -> void:
	var material := StandardMaterial3D.new()

	material.albedo_texture = dust_texture
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true

	blood_mesh = QuadMesh.new()
	blood_mesh.size = Vector2.ONE * blood_size
	blood_mesh.material = material


func play_enemy_impact(
	hit_position: Vector3,
	normal: Vector3
) -> void:

	if normal.length_squared() < 0.001:
		return

	normal = normal.normalized()

	spawn_blood(hit_position, normal)


func spawn_blood(
	hit_position: Vector3,
	normal: Vector3
) -> void:

	var particles := CPUParticles3D.new()

	particles.emitting = false
	particles.one_shot = true
	particles.explosiveness = 1.0
	particles.local_coords = false

	particles.mesh = blood_mesh
	particles.amount = blood_amount
	particles.lifetime = blood_lifetime
	particles.lifetime_randomness = 0.4

	particles.direction = normal
	particles.spread = 50.0

	particles.initial_velocity_min = 0.8
	particles.initial_velocity_max = 2.5

	particles.gravity = Vector3(0, -5.0, 0)

	particles.damping_min = 1.0
	particles.damping_max = 3.0

	particles.scale_amount_min = 0.4
	particles.scale_amount_max = 1.2

	particles.cast_shadow = \
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Цвет и исчезновение частиц
	var fade := Gradient.new()

	fade.offsets = PackedFloat32Array([
		0.0, 0.25, 0.65, 1.0
	])

	fade.colors = PackedColorArray([
		Color(0.65, 0.035, 0.025, 0.85),
		Color(0.45, 0.02, 0.015, 0.7),
		Color(0.25, 0.01, 0.01, 0.35),
		Color(0.15, 0.01, 0.01, 0.0)
	])

	particles.color_ramp = fade

	# Изменение размера
	var size_curve := Curve.new()

	size_curve.add_point(Vector2(0.0, 0.4))
	size_curve.add_point(Vector2(0.2, 1.0))
	size_curve.add_point(Vector2(0.6, 0.7))
	size_curve.add_point(Vector2(1.0, 0.2))

	particles.scale_amount_curve = size_curve

	get_tree().current_scene.add_child(particles)

	particles.global_transform = Transform3D(
		Basis.IDENTITY,
		hit_position + normal * 0.04
	)

	particles.finished.connect(particles.queue_free)

	particles.restart()
	particles.emitting = true
