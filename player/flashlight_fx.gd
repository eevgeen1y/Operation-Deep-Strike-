extends SpotLight3D

@export var spill: SpotLight3D          # перетащи сюда FlashlightSpill
@export var base_energy := 4.0
@export var spill_energy := 0.6
@export var bounce_strength := 0.15     # яркость отскока от стены
@export var bounce_color := Color(1.0, 0.85, 0.65)

var bounce: OmniLight3D
var was_on := true
var stutter_left := 0.0
var player: Node

@export var bounce_follow := 20.0        # как быстро свет догоняет точку (меньше = плавнее)
@export var bounce_fade := 6.0          # скорость плавного изменения яркости

var bounce_target := Vector3.ZERO
var bounce_energy_target := 0.0
var bounce_has_pos := false

func _ready() -> void:
	player = get_tree().get_first_node_in_group("player")
	light_projector = _make_lens_texture()

	bounce = OmniLight3D.new()
	bounce.omni_range = 5.0
	bounce.light_color = bounce_color
	bounce.shadow_enabled = false
	bounce.top_level = true            # двигаем в мировых координатах
	add_child(bounce)


func _make_lens_texture() -> ImageTexture:
	var size := 256
	var img := Image.create(size, size, true, Image.FORMAT_RGB8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.04
	noise.seed = 7
	for y in size:
		for x in size:
			var p := Vector2(x, y) / float(size) * 2.0 - Vector2.ONE
			var r := p.length()
			var a := atan2(p.y, p.x)

			# ядро с мягким плечом
			var v := 1.0 - smoothstep(0.0, 0.85, r) * 0.45
			# тёмное кольцо у края и яркий ободок рефлектора
			v *= 1.0 - 0.35 * smoothstep(0.62, 0.78, r) * (1.0 - smoothstep(0.78, 0.86, r))
			v += 0.25 * exp(-pow((r - 0.9) * 22.0, 2.0))
			# грани рефлектора и неровности стекла
			v *= 0.94 + 0.06 * sin(a * 12.0)
			v *= 0.9 + 0.1 * (noise.get_noise_2d(x, y) * 0.5 + 0.5) * 2.0
			# обрезаем по краю конуса
			v *= 1.0 - smoothstep(0.94, 1.0, r)
			v = clampf(v, 0.0, 1.0)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _process(delta: float) -> void:
	# подмигивание при включении
	if visible and not was_on:
		stutter_left = 0.25
	was_on = visible

	var mult := 1.0
	if stutter_left > 0.0:
		stutter_left -= delta
		mult = 1.0 if randf() > 0.55 else 0.15
	elif player and player.get("sprinting"):
		mult = 0.92 + randf() * 0.08      # на бегу чуть «плавает»

	light_energy = base_energy * mult
	if spill:
		spill.light_energy = spill_energy * mult
		spill.visible = visible

	_update_bounce(mult, delta)


func _update_bounce(mult: float, delta: float) -> void:
	var from := global_position
	var dir := -global_transform.basis.z
	var target_energy := 0.0

	if visible:
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * spot_range)
		q.collision_mask = 1
		if player:
			q.exclude = [player.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			# смещаем точку от стены вдоль луча, а не вдоль нормали:
			# так при переходе между гранями угла она не прыгает на другую сторону
			var pos: Vector3 = hit["position"] - dir * 0.8
			if not bounce_has_pos:
				bounce.global_position = pos
				bounce_has_pos = true
			bounce_target = pos
			var dist: float = from.distance_to(hit["position"])
			target_energy = bounce_strength * mult * clampf(1.0 - dist / spot_range, 0.15, 1.0)

	# плавное движение и плавная яркость
	bounce.global_position = bounce.global_position.lerp(
		bounce_target, 1.0 - exp(-bounce_follow * delta))
	bounce.light_energy = lerpf(
		bounce.light_energy, target_energy, 1.0 - exp(-bounce_fade * delta))
	bounce.visible = bounce.light_energy > 0.01
