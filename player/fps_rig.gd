extends Node3D

@export var blend_time := 0.15
@export var idle_speed := 1.0

@export_group("Наклон рук")
@export var follow_pitch := true
@export_range(0.0, 1.0, 0.05) var pitch_strength := 1.0
@export_range(1.0, 60.0, 1.0) var pitch_smooth := 22.0
# Руки ведут движение, камера догоняет.
@export var instant_hand_pitch := true
# 0 = исходный центр FPSRig, 1 = фактическая позиция камеры.
@export_range(0.0, 1.0, 0.05) var camera_pivot_weight := 0.75

@export_group("Анимации действий")
@export_range(0.0, 0.3, 0.01) var action_blend_time := 0.03
@export_range(0.1, 5.0, 0.05) var shot_speed := 1.0
@export_range(0.1, 5.0, 0.05) var draw_speed := 1.0
# Полный клип Shot может отклонять модель от управляющего направления.
# По умолчанию отдача процедурная, без прерывания позы Idle.
@export var use_shot_animation := false

@export_group("Прицеливание — визуальное")
@export var aim_enabled := true
# Целевая позиция целика относительно фактического объектива Camera3D.
# X вправо, Y вверх, -Z вперёд. Значения в метрах.
@export var aim_sight_offset := Vector3(0.0, 0.0, -0.20)
# Резервное прежнее смещение, пока маркер ADSSight не создан.
@export var aim_offset := Vector3(-0.08, 0.04, 0.06)
# Дополнительный поворот в осях камеры, в градусах.
@export var aim_rotation := Vector3.ZERO
@export_range(1.0, 40.0, 1.0) var aim_smooth := 12.0
# Уменьшение исходного FOV камеры в процентах при ADS. 0 = без зума.
@export_range(0.0, 35.0, 1.0) var aim_fov_reduction := 15.0

@export_group("Покачивание при движении")
@export var bob_enabled := true
@export var bob_amplitude := Vector2(0.018, 0.012)
# 0 = проверенное положение рук, 1 = полная компенсация поворота груди.
@export_range(0.0, 1.0, 0.05) var hip_stabilization := 0.65
@export_range(0.1, 3.0, 0.05) var bob_cycles_per_meter := 0.85
@export_range(1.0, 40.0, 1.0) var bob_smooth := 12.0
@export_range(0.0, 1.0, 0.05) var bob_ads_strength := 0.25
@export_range(0.0, 1.0, 0.05) var bob_crouch_strength := 0.65
@export_range(1.0, 3.0, 0.05) var bob_run_strength := 1.5

@export_group("Процедурная отдача")
@export_range(0.0, 3.0, 0.05) var recoil_pitch_strength := 1.0
@export_range(0.0, 10.0, 0.1) var recoil_max_angle := 4.0
@export_range(1.0, 40.0, 1.0) var recoil_return := 16.0
@export_range(0.0, 1.0, 0.05) var recoil_ads_strength := 0.7

@export_group("Вспышка выстрела")
@export var flash_enabled := true
@export var flash_color := Color(1.0, 0.7, 0.35)
@export_range(0.01, 0.5, 0.01) var flash_size := 0.16
@export_range(0.01, 0.15, 0.005) var flash_duration := 0.045
@export_range(0.0, 5.0, 0.1) var flash_light_energy := 1.2
@export_range(0.1, 8.0, 0.1) var flash_light_range := 3.0

@export_group("Дым после выстрела")
@export var smoke_enabled := true
@export_range(0.15, 2.0, 0.05) var smoke_lifetime := 0.65
@export_range(0.01, 0.3, 0.01) var smoke_start_size := 0.06
@export_range(0.05, 0.8, 0.01) var smoke_end_size := 0.22
@export_range(0.0, 1.0, 0.01) var smoke_opacity := 0.24
@export var smoke_color := Color(0.53, 0.55, 0.57)

@export_group("Вылет гильз — визуальный эффект")
@export var casing_enabled := true
@export_range(0.2, 3.0, 0.1) var casing_lifetime := 1.2
@export_range(0.5, 2.0, 0.05) var casing_size := 1.0
@export_range(0.1, 3.0, 0.1) var casing_side_speed := 1.3
@export_range(0.1, 2.0, 0.1) var casing_up_speed := 0.8
@export_range(0.0, 15.0, 0.5) var casing_spin := 9.0
@export var casing_color := Color(0.65, 0.46, 0.22)

@onready var anim: AnimationPlayer = $AnimatedArms.find_child("AnimationPlayer", true, false) as AnimationPlayer
@onready var aim_sight: Marker3D = get_node_or_null("ADSSight") as Marker3D

var player: CharacterBody3D
var head: Node3D
var camera: Camera3D
var base_fov := 75.0
var base_basis: Basis
var base_position: Vector3
var ads_reference_basis := Basis.IDENTITY
var ads_reference_ready := false
var bob_phase := 0.0
var bob_offset := Vector2.ZERO
var recoil_angle := 0.0
var current_pitch := 0.0
var aim_weight := 0.0
var idle: StringName
var shot: StringName
var draw: StringName
var reload: StringName
var reload_full: StringName
var action_clip: StringName = &""
var reload_active := false
var current_weapon := "rifle"
var weapons: Node
var ready_for_actions := false
var last_aim_allowed := false
var flash_mesh: MeshInstance3D
var flash_quad: QuadMesh
var flash_mat: ShaderMaterial
var flash_light: OmniLight3D
var flash_remaining := 0.0
var flash_just_started := false
var smoke_muzzle: Marker3D
var smoke_shader: Shader
var smoke_puffs: Array[Dictionary] = []
const MAX_SMOKE_PUFFS := 32
var casing_marker: Marker3D
var casing_mesh: CylinderMesh
var casing_cap_mesh: CylinderMesh
var casings: Array[Dictionary] = []
const MAX_CASINGS := 24

func _ready() -> void:
	var node := get_parent()
	while node != null and not (node is CharacterBody3D):
		node = node.get_parent()
	player = node as CharacterBody3D
	if anim == null or player == null:
		push_error("FPSRig: AnimationPlayer or PLAYER not found")
		set_process(false)
		return

	# Обновляем визуальный ADS после Weapons._process().
	process_priority = 10
	_ensure_aim_input()
	base_basis = basis
	base_position = position
	camera = player.get_node_or_null("Head/Camera3D") as Camera3D
	if is_instance_valid(camera):
		base_fov = camera.fov
	head = player.get_node_or_null("Head") as Node3D
	if head == null:
		push_warning("FPSRig: Head not found, pitch disabled")
	if aim_sight == null:
		push_warning("FPSRig: add Marker3D ADSSight as direct child for camera-relative ADS; using old Aim Offset until then")

	print("FPS ADS: marker=", is_instance_valid(aim_sight), ", camera=", is_instance_valid(camera), ", enabled=", aim_enabled)
	print("FPS animations: ", anim.get_animation_list())
	idle = _find_clip("ak_idle")
	shot = _find_clip("ak_shot")
	draw = _find_clip("ak_draw")
	reload = _find_clip("ak_reload")
	reload_full = _find_clip("ak_reload_full")
	if idle == &"":
		push_error("FPSRig: Idle animation not found")
		set_process(false)
		return

	anim.get_animation(idle).loop_mode = Animation.LOOP_LINEAR
	for clip in [shot, reload, reload_full, draw]:
		if clip != &"":
			anim.get_animation(clip).loop_mode = Animation.LOOP_NONE
	if draw == &"":
		push_warning("FPSRig: AK_Draw not found, using Idle on switch")
	if shot == &"" or reload == &"":
		push_warning("FPSRig: AK_Shot or AK_Reload not found")
	anim.active = true
	anim.animation_finished.connect(_on_animation_finished)
	weapons = player.get_node_or_null("Weapons")
	if weapons != null:
		var selected: Variant = weapons.get("current")
		if selected != null:
			current_weapon = String(selected)
	add_to_group("arms")
	ready_for_actions = true
	_play(idle, idle_speed)
	anim.advance(0.0)
	_build_muzzle_flash()
	_build_muzzle_smoke()
	_build_casings()
	_update_visibility()

func _process(delta: float) -> void:
	if not ads_reference_ready:
		_capture_ads_reference()
	_update_visibility()
	_update_aim_weight(delta)
	_update_aim_fov(delta)
	_update_motion_effects(delta)
	_update_pitch(delta)
	_update_muzzle_flash(delta)
	_update_muzzle_smoke(delta)
	_update_casings(delta)
	if visible and action_clip == &"":
		_update_locomotion()

func _update_visibility() -> void:
	visible = current_weapon == "rifle" and player.get("carried") == null

func _update_locomotion() -> void:
	# Ноги продолжают Walk/Run/Crouch через AnimationTree игрока.
	# Руки не используют клипы, которые поворачивают ствол в сторону.
	_play(idle, idle_speed)


func _update_motion_effects(delta: float) -> void:
	var real_velocity: Vector3 = player.get_real_velocity()
	var speed: float = Vector2(real_velocity.x, real_velocity.z).length()
	var target := Vector2.ZERO
	if bob_enabled and visible and player.is_on_floor() and speed > 0.12:
		bob_phase = fposmod(bob_phase + speed * bob_cycles_per_meter * TAU * delta, TAU)
		var strength: float = clampf(speed / 2.8, 0.0, 1.0)
		if bool(player.get("sprinting")):
			strength *= bob_run_strength
		if bool(player.get("crouching")):
			strength *= bob_crouch_strength
		strength *= lerpf(1.0, bob_ads_strength, aim_weight)
		# Только перенос, без отклонения направления ствола от взгляда.
		target = Vector2(sin(bob_phase), sin(bob_phase * 2.0)) * bob_amplitude * strength
	bob_offset = bob_offset.lerp(target, 1.0 - exp(-bob_smooth * delta))
	recoil_angle *= exp(-recoil_return * delta)


# Существующая игровая система вызывает эти методы через группу arms.
# Никакой отдельной обработки кнопок стрельбы или перезарядки здесь нет.
func on_switch(id: String) -> void:
	if not ready_for_actions:
		return
	_hide_muzzle_flash()
	current_weapon = id
	recoil_angle = 0.0
	bob_offset = Vector2.ZERO
	aim_weight = 0.0
	action_clip = &""
	reload_active = false
	anim.stop(true)
	_update_visibility()
	if visible and draw != &"":
		_play_action(draw, draw_speed)
	else:
		_play(idle, idle_speed)

# Используется Weapons, чтобы не стрелять в середине доставания.
func can_fire() -> bool:
	return ready_for_actions and visible and not reload_active and (action_clip == &"" or action_clip == shot)


func can_aim() -> bool:
	return aim_enabled and can_fire()


func on_fire(kick: float) -> void:
	if not ready_for_actions or current_weapon != "rifle" or reload_active:
		return
	_show_muzzle_flash()
	_spawn_muzzle_smoke()
	_spawn_casing()
	var strength: float = lerpf(1.0, recoil_ads_strength, aim_weight)
	recoil_angle = minf(recoil_angle + maxf(kick, 0.0) * recoil_pitch_strength * strength, deg_to_rad(recoil_max_angle))
	if use_shot_animation and shot != &"":
		_play_action(shot, shot_speed)

func on_reload(duration: float) -> void:
	if not ready_for_actions or current_weapon != "rifle":
		return
	var clip := reload
	# Выбираем полную перезарядку, если игровой магазин уже пуст.
	if is_instance_valid(weapons) and reload_full != &"":
		var inventory: Variant = weapons.get("ammo")
		if inventory is Dictionary and inventory.has("rifle"):
			if int(inventory["rifle"].get("mag", 1)) == 0:
				clip = reload_full
	if clip == &"":
		clip = reload_full
	if clip == &"":
		return
	reload_active = true
	var speed: float = anim.get_animation(clip).length / maxf(duration, 0.01)
	_play_action(clip, maxf(speed, 0.01))

func on_melee() -> void:
	# Для ножа отдельная модель и анимации будут подключены позже.
	pass

func _play_action(clip: StringName, speed: float) -> void:
	var restart: bool = anim.current_animation == clip and anim.is_playing()
	action_clip = clip
	anim.speed_scale = speed
	if restart:
		# Повторный игровой выстрел начинает тот же клип с начала.
		anim.seek(0.0, true)
	else:
		anim.play(clip, action_blend_time)
		anim.advance(0.0)

func _on_animation_finished(clip: StringName) -> void:
	if clip == action_clip:
		action_clip = &""
		reload_active = false

func _find_clip(suffix: String) -> StringName:
	for clip in anim.get_animation_list():
		if String(clip).to_lower().ends_with(suffix):
			return StringName(clip)
	return &""

func _play(clip: StringName, speed: float) -> void:
	if anim.current_animation != clip or not anim.is_playing():
		anim.play(clip, blend_time)
	anim.speed_scale = speed

func _ensure_aim_input() -> void:
	# Сохраняем существующие привязки, добавляем ПКМ, если её нет.
	if not InputMap.has_action(&"aim"):
		InputMap.add_action(&"aim")
	var mouse_event := InputEventMouseButton.new()
	mouse_event.button_index = MOUSE_BUTTON_RIGHT
	if not InputMap.action_has_event(&"aim", mouse_event):
		InputMap.action_add_event(&"aim", mouse_event)
		print("FPS ADS: RMB added to aim action (runtime)")

func _update_aim_weight(delta: float) -> void:
	var requested: bool = bool(player.get("aiming"))
	var wants_aim: bool = (
		aim_enabled and visible and is_instance_valid(camera)
		and requested and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and not bool(player.get("dead")) and not bool(player.get("sprinting"))
		and not reload_active and (action_clip == &"" or action_clip == shot)
	)
	last_aim_allowed = wants_aim
	var target_weight: float = 1.0 if wants_aim else 0.0
	aim_weight = lerpf(aim_weight, target_weight, 1.0 - exp(-aim_smooth * delta))
	if absf(aim_weight - target_weight) < 0.0001:
		aim_weight = target_weight

# Используем тот же флаг ADS, что и для рук. Даже при смене оружия,
# когда aim_weight сбрасывается, FOV возвращается плавно.
func _update_aim_fov(delta: float) -> void:
	if not is_instance_valid(camera):
		return
	var target_fov := base_fov
	if last_aim_allowed:
		target_fov = base_fov * (1.0 - aim_fov_reduction / 100.0)
	var next_fov := lerpf(camera.fov, target_fov, 1.0 - exp(-aim_smooth * delta))
	camera.fov = target_fov if absf(next_fov - target_fov) < 0.01 else next_fov

func _exit_tree() -> void:
	if is_instance_valid(camera):
		camera.fov = base_fov
	for data in casings:
		var piece: Node3D = data["node"]
		if is_instance_valid(piece):
			piece.queue_free()
	casings.clear()

# Калибруем исходную ориентацию в нейтральной позе груди.
# Первый _process выполняется после _ready родительского PLAYER.
func _capture_ads_reference() -> void:
	var chest := get_parent() as Node3D
	var player_basis := player.global_transform.basis.orthonormalized()
	var chest_in_player := player_basis.inverse() * chest.global_transform.basis.orthonormalized()
	var reference: Variant = player.get("bodycam_reference_basis")
	if reference is Basis and bool(player.get("bodycam_initialized")) and player.has_method("_bodycam_local_pose"):
		var bone_pose: Transform3D = player.call("_bodycam_local_pose")
		var reference_basis: Basis = reference
		# Сохраняем относительную ориентацию самого BoneAttachment3D.
		chest_in_player = reference_basis * bone_pose.basis.orthonormalized().inverse() * chest_in_player
	ads_reference_basis = (chest_in_player * base_basis.orthonormalized()).orthonormalized()
	ads_reference_ready = true


func _hip_view_basis() -> Basis:
	var player_basis: Basis = player.global_transform.basis.orthonormalized()
	var pitch: float = current_pitch
	if follow_pitch and instant_hand_pitch and is_instance_valid(head):
		pitch = head.rotation.x * pitch_strength
	return player_basis * Basis(Vector3.RIGHT, pitch)


# Одна управляющая ориентация для визуального рига и игровой стрельбы.
# Руки ведут в hip fire; в ADS плавно совмещаются с фактической камерой.
func get_fire_basis() -> Basis:
	var hip_view: Basis = _hip_view_basis()
	var view: Basis = hip_view
	if is_instance_valid(camera):
		view = hip_view.slerp(camera.global_transform.basis.orthonormalized(), aim_weight)
	return (view * Basis(Vector3.RIGHT, recoil_angle)).orthonormalized()


func _update_pitch(delta: float) -> void:
	var target_pitch: float = 0.0
	if follow_pitch and is_instance_valid(head):
		target_pitch = head.rotation.x * pitch_strength
	current_pitch = target_pitch if instant_hand_pitch else lerpf(current_pitch, target_pitch, 1.0 - exp(-pitch_smooth * delta))

	# Возвращаем проверенную локальную позицию, масштаб и точку вращения.
	var chest := get_parent() as Node3D
	var chest_basis: Basis = chest.global_transform.basis
	var chest_inverse: Basis = chest_basis.inverse()
	var player_right: Vector3 = player.global_transform.basis.x.normalized()
	var local_axis: Vector3 = (chest_inverse * player_right).normalized()
	var pivot: Vector3 = base_position
	if is_instance_valid(camera):
		pivot = base_position.lerp(chest.to_local(camera.global_position), camera_pivot_weight)
	var pitch_basis := Basis(local_axis, current_pitch)
	var hip_origin: Vector3 = pivot + pitch_basis * (base_position - pivot)
	var hip_local_basis: Basis = pitch_basis * base_basis
	var hip_world_basis: Basis = chest_basis * hip_local_basis
	var world_scale: Vector3 = hip_world_basis.get_scale()
	var hip_view: Basis = _hip_view_basis()
	var hip_rotation: Basis = hip_world_basis.orthonormalized()
	var stable_rotation: Basis = (hip_view * ads_reference_basis).orthonormalized()
	# Стабилизируем только ориентацию; не пересчитываем позицию плеч.
	var rotation: Basis = hip_rotation.slerp(stable_rotation, hip_stabilization)
	var camera_basis: Basis = hip_view
	if is_instance_valid(camera):
		camera_basis = camera.global_transform.basis.orthonormalized()
		var ads_rotation: Basis = (camera_basis * Basis.from_euler(aim_rotation * (PI / 180.0)) * ads_reference_basis).orthonormalized()
		rotation = rotation.slerp(ads_rotation, aim_weight)
	# Только угловая отдача, без толчка оружия назад к объективу.
	var view: Basis = hip_view.slerp(camera_basis, aim_weight)
	var recoil_rotation: Basis = view * Basis(Vector3.RIGHT, recoil_angle) * view.inverse()
	rotation = (recoil_rotation * rotation).orthonormalized()
	var final_basis: Basis = chest_inverse * rotation * Basis.from_scale(world_scale)
	var final_origin: Vector3 = hip_origin
	if is_instance_valid(camera) and aim_weight > 0.0:
		if is_instance_valid(aim_sight):
			var target_world: Vector3 = camera.global_position + camera_basis * aim_sight_offset
			var ads_origin: Vector3 = chest.to_local(target_world) - final_basis * aim_sight.position
			final_origin = hip_origin.lerp(ads_origin, aim_weight)
		else:
			final_origin += chest_inverse * (camera_basis * aim_offset * aim_weight)
	# Покачивание только поперёк линии взгляда, без приближения к камере.
	final_origin += chest_inverse * (view * Vector3(bob_offset.x, bob_offset.y, 0.0))
	transform = Transform3D(final_basis, final_origin)


# Только визуальные эффекты; готовые анимации не изменяются.
func _build_muzzle_flash() -> void:
	var muzzle := find_child("Muzzle", true, false) as Marker3D
	if muzzle == null:
		push_warning("FPSRig: add Marker3D named Muzzle to enable flash")
		return
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec4 col : source_color;
uniform float intensity = 1.0;
uniform float rot = 0.0;

float flash_hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float flash_noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(flash_hash(i), flash_hash(i + vec2(1.0, 0.0)), f.x),
        mix(flash_hash(i + vec2(0.0, 1.0)), flash_hash(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}

void vertex() {
    MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
    vec2 p = (UV - 0.5) * 2.0;
    float c = cos(rot);
    float s = sin(rot);
    p = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
    float seed = rot * 13.7;
    float r = length(p);

    // Irregular edges and fine turbulent detail.
    float n = flash_noise(p * 6.0 + vec2(seed));
    float detail = flash_noise(p * 19.0 + vec2(seed, -seed));
    vec2 q = p + 0.10 * vec2(n - 0.5, detail - 0.5);
    float core = exp(-dot(q, q) * 22.0);
    float plume = 0.0;

    // Unequal, tapered flame lobes rather than a symmetrical star.
    for (int i = 0; i < 6; i++) {
        float k = float(i);
        float a = k * 1.0472 + (flash_hash(vec2(k, seed)) - 0.5) * 1.0;
        vec2 dir = vec2(cos(a), sin(a));
        float reach = mix(0.30, 0.86, flash_hash(vec2(seed + 9.0, k)));
        float width = mix(0.08, 0.19, flash_hash(vec2(k + 17.0, seed)));
        float along = dot(q, dir);
        float across = dot(q, vec2(-dir.y, dir.x));
        float t = clamp(along / reach, 0.0, 1.0);
        float taper = mix(width, 0.018, t * t);
        across += (n - 0.5) * 0.12 * t;
        float lobe = exp(-pow(across / taper, 2.0));
        lobe *= smoothstep(-0.10, 0.08, along);
        lobe *= 1.0 - smoothstep(reach * 0.35, reach, along);
        lobe *= mix(0.45, 1.0, flash_hash(vec2(k + 37.0, seed)));
        plume = max(plume, lobe);
    }

    float flame = max(core, plume * (0.55 + 0.45 * detail));
    float halo = exp(-r * r * 8.0) * 0.16;
    float edge = 1.0 - smoothstep(0.76, 0.99, r);
    float life = clamp(intensity, 0.0, 1.0);
    float opacity = clamp((flame + halo) * edge * life, 0.0, 1.0);
    if (opacity < 0.003) {
        discard;
    }

    // Hot white center, yellow flame and warm, transparent edges.
    vec3 orange = col.rgb;
    vec3 yellow = mix(orange, vec3(1.0, 0.92, 0.55), smoothstep(0.08, 0.65, flame));
    vec3 hot = mix(yellow, vec3(1.0, 0.99, 0.94), smoothstep(0.35, 0.95, core));
    ALBEDO = hot * (1.0 + 0.8 * core * life);
    ALPHA = opacity;
}
"""
	flash_mat = ShaderMaterial.new()
	flash_mat.shader = sh
	flash_mat.set_shader_parameter("col", flash_color)
	flash_quad = QuadMesh.new()
	flash_quad.size = Vector2.ONE * flash_size
	flash_mesh = MeshInstance3D.new()
	flash_mesh.name = "ShotFlash"
	flash_mesh.mesh = flash_quad
	flash_mesh.material_override = flash_mat
	flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Шейдер строит billboard в мировом масштабе, поэтому расширяем AABB.
	flash_mesh.extra_cull_margin = 0.5
	flash_mesh.hide()
	muzzle.add_child(flash_mesh)
	flash_light = OmniLight3D.new()
	flash_light.name = "ShotLight"
	flash_light.omni_range = flash_light_range
	flash_light.light_specular = 0.05
	flash_light.light_color = flash_color
	flash_light.shadow_enabled = false
	flash_light.light_energy = 0.0
	flash_light.hide()
	muzzle.add_child(flash_light)


func _show_muzzle_flash() -> void:
	if not flash_enabled or not is_instance_valid(flash_mesh) or not visible:
		return
	flash_remaining = flash_duration
	flash_just_started = true
	flash_quad.size = Vector2.ONE * flash_size * randf_range(0.8, 1.2)
	flash_mat.set_shader_parameter("rot", randf() * TAU)
	flash_mat.set_shader_parameter("intensity", 1.0)
	flash_mesh.show()
	flash_light.light_energy = flash_light_energy
	flash_light.visible = flash_light_energy > 0.0


func _hide_muzzle_flash() -> void:
	flash_remaining = 0.0
	flash_just_started = false
	if is_instance_valid(flash_mesh):
		flash_mesh.hide()
	if is_instance_valid(flash_light):
		flash_light.hide()
		flash_light.light_energy = 0.0


func _update_muzzle_flash(delta: float) -> void:
	if not is_instance_valid(flash_mesh):
		return
	if not visible or not flash_enabled:
		_hide_muzzle_flash()
		return
	if flash_remaining <= 0.0:
		return
	# Не гасим вспышку в том же кадре, в котором поступил сигнал выстрела.
	if flash_just_started:
		flash_just_started = false
		return
	flash_remaining = maxf(flash_remaining - delta, 0.0)
	if flash_remaining <= 0.0:
		_hide_muzzle_flash()
		return
	var weight: float = flash_remaining / maxf(flash_duration, 0.001)
	flash_mat.set_shader_parameter("intensity", weight)
	flash_light.light_energy = flash_light_energy * weight


# Дым — отдельный визуальный эффект. Вспышка и игровые выстрелы не меняются.
func _build_muzzle_smoke() -> void:
	smoke_muzzle = find_child("Muzzle", true, false) as Marker3D
	if smoke_muzzle == null:
		return
	smoke_shader = Shader.new()
	smoke_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 smoke_tint : source_color = vec4(0.53, 0.55, 0.57, 1.0);
uniform float opacity = 0.24;
uniform float age = 0.0;
uniform float seed = 0.0;
float hash21(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float noise21(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
    MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
    vec2 p = (UV - 0.5) * 2.0;
    vec2 q = p * 3.0 + vec2(seed, -seed) + vec2(age * 0.5, -age * 0.8);
    float n = noise21(q) * 0.55 + noise21(q * 2.1) * 0.30 + noise21(q * 4.3) * 0.15;
    float edge = 1.0 - smoothstep(0.15, 1.0, length(p));
    float cloud = smoothstep(0.19, 0.73, n) * edge;
    float a = cloud * opacity;
    if (a < 0.002) { discard; }
    ALBEDO = smoke_tint.rgb * mix(0.75, 1.12, n);
    ALPHA = a;
}
"""


func _spawn_muzzle_smoke() -> void:
	if not smoke_enabled or not visible or not is_instance_valid(smoke_muzzle) or smoke_shader == null:
		return
	if smoke_puffs.size() >= MAX_SMOKE_PUFFS:
		var old: Dictionary = smoke_puffs.pop_front()
		var old_mesh: MeshInstance3D = old["mesh"]
		if is_instance_valid(old_mesh):
			old_mesh.queue_free()
	var puff := MeshInstance3D.new()
	puff.name = "SmokePuff"
	puff.top_level = true
	puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	puff.extra_cull_margin = 0.5
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * smoke_start_size
	puff.mesh = quad
	var mat := ShaderMaterial.new()
	mat.shader = smoke_shader
	mat.set_shader_parameter("smoke_tint", smoke_color)
	mat.set_shader_parameter("opacity", smoke_opacity)
	mat.set_shader_parameter("seed", randf_range(0.0, 100.0))
	puff.material_override = mat
	add_child(puff)
	var direction: Vector3 = -get_fire_basis().z.normalized()
	puff.global_position = smoke_muzzle.global_position + direction * 0.04
	var drift := direction * randf_range(0.18, 0.35) + Vector3.UP * randf_range(0.12, 0.24)
	smoke_puffs.append({"mesh": puff, "quad": quad, "mat": mat, "age": 0.0, "life": smoke_lifetime * randf_range(0.85, 1.15), "drift": drift})


func _update_muzzle_smoke(delta: float) -> void:
	for i in range(smoke_puffs.size() - 1, -1, -1):
		var data: Dictionary = smoke_puffs[i]
		var puff: MeshInstance3D = data["mesh"]
		if not is_instance_valid(puff):
			smoke_puffs.remove_at(i)
			continue
		var age: float = float(data["age"]) + delta
		var life: float = data["life"]
		if age >= life or not smoke_enabled or not visible:
			puff.queue_free()
			smoke_puffs.remove_at(i)
			continue
		data["age"] = age
		var t: float = clampf(age / maxf(life, 0.001), 0.0, 1.0)
		var drift: Vector3 = data["drift"]
		puff.global_position += drift * delta * (1.0 - 0.55 * t)
		var quad: QuadMesh = data["quad"]
		quad.size = Vector2.ONE * lerpf(smoke_start_size, smoke_end_size, t)
		var mat: ShaderMaterial = data["mat"]
		mat.set_shader_parameter("age", t)
		mat.set_shader_parameter("opacity", smoke_opacity * (1.0 - t) * (1.0 - t))


# Декоративные гильзы: только визуальные объекты, без игровых коллизий.
func _build_casings() -> void:
	casing_marker = get_node_or_null("ShellEject") as Marker3D
	if casing_marker == null:
		push_warning("FPSRig: add Marker3D ShellEject for visual casings")
		return
	var brass := StandardMaterial3D.new()
	brass.albedo_color = casing_color
	brass.metallic = 0.7
	brass.roughness = 0.42
	casing_mesh = CylinderMesh.new()
	casing_mesh.top_radius = 0.006
	casing_mesh.bottom_radius = 0.006
	casing_mesh.height = 0.045
	casing_mesh.radial_segments = 12
	casing_mesh.rings = 1
	casing_mesh.material = brass
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.15, 0.10, 0.06)
	dark.metallic = 0.3
	dark.roughness = 0.65
	casing_cap_mesh = CylinderMesh.new()
	casing_cap_mesh.top_radius = 0.0045
	casing_cap_mesh.bottom_radius = 0.0045
	casing_cap_mesh.height = 0.001
	casing_cap_mesh.radial_segments = 12
	casing_cap_mesh.rings = 1
	casing_cap_mesh.material = dark


func _spawn_casing() -> void:
	if not casing_enabled or not visible or not is_instance_valid(casing_marker) or casing_mesh == null:
		return
	if casings.size() >= MAX_CASINGS:
		var oldest: Dictionary = casings.pop_front()
		var old_piece: Node3D = oldest["node"]
		if is_instance_valid(old_piece):
			old_piece.queue_free()
	var piece := Node3D.new()
	piece.name = "VisualCasing"
	piece.top_level = true
	var body := MeshInstance3D.new()
	body.mesh = casing_mesh
	body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.add_child(body)
	var cap := MeshInstance3D.new()
	cap.mesh = casing_cap_mesh
	cap.position.y = 0.0228
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.add_child(cap)
	# Вне FPSRig: эффект не скрывается при смене оружия и не наследует масштаб рук.
	player.add_child(piece)
	var view: Basis = get_fire_basis()
	piece.global_transform = Transform3D(view * Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU)).scaled(Vector3.ONE * casing_size), casing_marker.global_position)
	var drift: Vector3 = view.x * casing_side_speed * randf_range(0.8, 1.2) + Vector3.UP * casing_up_speed * randf_range(0.8, 1.2)
	var axis := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized()
	if axis.is_zero_approx():
		axis = Vector3.RIGHT
	casings.append({"node": piece, "velocity": drift, "axis": axis, "age": 0.0})


func _update_casings(delta: float) -> void:
	for i in range(casings.size() - 1, -1, -1):
		var data: Dictionary = casings[i]
		var piece: Node3D = data["node"]
		var age: float = float(data["age"]) + delta
		if not is_instance_valid(piece) or not casing_enabled or age >= casing_lifetime:
			if is_instance_valid(piece):
				piece.queue_free()
			casings.remove_at(i)
			continue
		var drift: Vector3 = data["velocity"]
		drift += Vector3.DOWN * 5.0 * delta
		piece.global_position += drift * delta
		var axis: Vector3 = data["axis"]
		piece.global_rotate(axis, casing_spin * delta)
		data["velocity"] = drift
		data["age"] = age
