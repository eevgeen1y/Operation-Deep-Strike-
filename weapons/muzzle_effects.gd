extends Marker3D

@export_group("Muzzle Flash")
@export var flash_size: float = 0.18
@export var flash_duration: float = 0.025

@export_group("Flash Lighting")
@export var light_energy: float = 5.0
@export var light_range: float = 6.0
@export var light_duration: float = 0.06

@onready var muzzle_light: OmniLight3D = $"../MuzzleLight"

var light_timer: float = 0.0
var light_peak: float = 0.0

@export_group("Smoke")
@export var smoke_size: float = 0.045
@export var smoke_lifetime: float = 0.65
@export var smoke_opacity: float = 0.12
@export var smoke_speed: float = 0.9
@export var smoke_rise: float = 0.25

const RESOLUTION: int = 96

var flash: Sprite3D
var flash_timer: float = 0.0

var flash_textures: Array[ImageTexture] = []

var smoke_pool: Array[Sprite3D] = []
var smoke_ages: Array[float] = []
var smoke_velocities: Array[Vector3] = []

var smoke_index: int = 0


func _ready() -> void:
	setup_flash()
	setup_smoke()
	muzzle_light.omni_range = light_range
	muzzle_light.light_energy = 0.0
	muzzle_light.hide()


func create_texture(is_flash: bool) -> ImageTexture:
	var img := Image.create(
		RESOLUTION,
		RESOLUTION,
		false,
		Image.FORMAT_RGBA8
	)

	var noise := FastNoiseLite.new()
	noise.seed = randi()
	noise.frequency = 0.065

	for y in range(RESOLUTION):
		for x in range(RESOLUTION):

			var p := Vector2(x, y) / float(RESOLUTION - 1)
			p = p * 2.0 - Vector2.ONE

			var n: float = noise.get_noise_2d(x, y)

			var detail: float = noise.get_noise_2d(
				x * 3.0, y * 3.0
			)

			var color: Color

			if is_flash:

				# Неравномерная форма вспышки
				var q := p

				q.x += n * 0.22
				q.y += detail * 0.15

				q.x *= 0.85
				q.y *= 1.35

				var r: float = q.length()

				# Рваные полупрозрачные края
				var edge: float = (
					0.58 + n * 0.32 + detail * 0.12
				)

				var alpha: float = 1.0 - smoothstep(
					0.08, edge, r
				)

				alpha *= 1.0 - smoothstep(
					0.7, 1.0, p.length()
				)

				# Белый центр и тёплые края
				var heat: float = clampf(
					1.0 - r * 1.65 + n * 0.15,
					0.0, 1.0
				)

				color = Color("#D96C25").lerp(
					Color("#FFF0C9"), heat
				)

				color = color.lerp(
					Color.WHITE,
					pow(heat, 4.0)
				)

				color.a = alpha

			else:

				# Неравномерная структура дыма
				var r: float = p.length()

				var density: float = clampf(
					0.45 + n * 0.8 + detail * 0.2,
					0.0, 1.0
				)

				var alpha: float = (
					1.0 - smoothstep(0.05, 0.95, r)
				) * density

				color = Color(
					0.55, 0.55, 0.53, alpha
				)

			img.set_pixel(x, y, color)

	return ImageTexture.create_from_image(img)


func create_sprite(texture: Texture2D) -> Sprite3D:
	var sprite := Sprite3D.new()

	sprite.texture = texture
	sprite.pixel_size = 1.0 / RESOLUTION

	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED

	sprite.shaded = false

	sprite.cast_shadow = \
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	add_child(sprite)

	sprite.top_level = true
	sprite.global_transform = Transform3D.IDENTITY
	sprite.hide()

	return sprite


func setup_flash() -> void:
	for i in range(4):
		flash_textures.append(create_texture(true))

	flash = create_sprite(flash_textures[0])


func setup_smoke() -> void:
	var texture := create_texture(false)

	for i in range(12):
		var sprite := create_sprite(texture)

		smoke_pool.append(sprite)
		smoke_ages.append(smoke_lifetime)
		smoke_velocities.append(Vector3.ZERO)


func get_smoke_direction() -> Vector3:
	var forward := -global_transform.basis.z.normalized()

	var camera := get_viewport().get_camera_3d()

	if camera != null:
		var camera_forward := (
			-camera.global_transform.basis.z.normalized()
		)

		# Защита от неправильной ориентации маркера
		if forward.dot(camera_forward) < 0.0:
			forward = camera_forward

	return forward


func play_effect() -> void:
	light_timer = light_duration

	light_peak = light_energy * randf_range(0.85, 1.15)

	muzzle_light.light_energy = light_peak
	muzzle_light.show()

	var forward := get_smoke_direction()

	# Вспышка
	flash.texture = flash_textures.pick_random()

	flash.flip_h = randf() > 0.5
	flash.flip_v = randf() > 0.5

	flash.global_position = global_position

	flash.pixel_size = (
		flash_size * randf_range(0.8, 1.15)
	) / RESOLUTION

	flash.modulate = Color.WHITE
	flash_timer = flash_duration
	flash.show()

	# Дым
	var smoke := smoke_pool[smoke_index]

	smoke.global_position = (
		global_position + forward * 0.06
	)

	smoke.pixel_size = smoke_size / RESOLUTION

	smoke.modulate = Color(
		1.0, 1.0, 1.0, smoke_opacity
	)

	smoke_ages[smoke_index] = 0.0

	smoke_velocities[smoke_index] = (
		forward * smoke_speed +
		Vector3.UP * smoke_rise
	)

	smoke.show()

	smoke_index = (
		smoke_index + 1
	) % smoke_pool.size()


func _process(delta: float) -> void:
	
	if light_timer > 0.0:

		var weight: float = clampf(
			light_timer / light_duration,
			0.0, 1.0
		)

		muzzle_light.light_energy = (
			light_peak * pow(weight, 2.0)
		)

		light_timer -= delta

	else:
		muzzle_light.light_energy = 0.0
		muzzle_light.hide()

	# Вспышка
	if flash_timer > 0.0:
		flash.global_position = global_position

		flash.modulate.a = pow(
			clampf(
				flash_timer / flash_duration,
				0.0, 1.0
			),
			2.0
		)

		flash_timer -= delta

		if flash_timer <= 0.0:
			flash.hide()

	# Дым
	for i in range(smoke_pool.size()):

		if smoke_ages[i] >= smoke_lifetime:
			continue

		smoke_ages[i] += delta

		var smoke := smoke_pool[i]

		var t: float = clampf(
			smoke_ages[i] / smoke_lifetime,
			0.0, 1.0
		)

		smoke.global_position += (
			smoke_velocities[i] * delta
		)

		# Плавное торможение дыма
		smoke_velocities[i] *= exp(-1.6 * delta)

		smoke_velocities[i].y += delta * 0.1

		# Расширение облака
		smoke.pixel_size = (
			smoke_size * (1.0 + t * 3.0)
		) / RESOLUTION

		smoke.modulate.a = (
			smoke_opacity * pow(1.0 - t, 2.0)
		)

		if t >= 1.0:
			smoke.hide()
