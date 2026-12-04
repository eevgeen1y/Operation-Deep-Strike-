extends CharacterBody3D

const BODY_CLIPS := [
	"idle", "walk", "walk_back", "walk_left", "walk_right", "run",
	"crouch_idle", "crouch_walk", "crouch_back", "crouch_left", "crouch_right",
	"jump_up", "jump_loop", "jump_down"
]

@export_group("Скорость")
@export var acceleration := 12.0
@export var air_control := 3.0
@export var jump_velocity := 4.0

@export_group("Скорость по анимациям")
# Если клип уже In Place, используем значения ниже.
@export var auto_match_animation_speed := true
@export var walk_anim_speed := 1.8
@export var walk_back_anim_speed := 1.8
@export var run_anim_speed := 4.0
@export var crouch_anim_speed := 1.2
@export var crouch_back_anim_speed := 1.2
@export var crouch_side_anim_speed := 1.2
@export var walk_right_anim_speed := 1.8
@export var crouch_right_anim_speed := 1.2
@export var walk_forward_speed := 2.8
@export var walk_backward_speed := 2.2
# Общая физическая скорость ходьбы влево и вправо.
@export var walk_right_speed := 2.6
@export_range(0.1, 3.0, 0.05) var side_anim_max_speed := 1.5
@export_range(0.5, 2.0, 0.05) var sprint_speed_mult := 1.1

@export_range(0.5, 1.0, 0.05) var diagonal_sprint_mult := 0.9
@export_range(0.0, 0.5, 0.05) var sprint_side_blend := 0.35
@export var direction_blend_speed := 12.0

@export_group("Прыжки")
# Начинаем готовиться к контакту с полом заранее.
@export_range(0.0, 0.25, 0.01) var landing_lead_time := 0.12
@export_range(0.03, 0.2, 0.01) var landing_blend_time := 0.06
@export_range(0.05, 0.5, 0.01) var landing_move_recovery := 0.20

@export_group("Камера")
@export var mouse_sens := 0.002
@export var cam_offset := Vector3.ZERO
@export_range(0.0, 89.0, 1.0) var look_up_limit := 60.0
@export_range(0.0, 89.0, 1.0) var look_down_limit := 55.0

@export_group("Bodycam — крепление к телу")
@export var bodycam_enabled := true
@export var bodycam_bone := "UpperChest"
# Смещение от кости в осях игрока: X вправо, Y вверх, -Z вперёд.
@export var bodycam_mount_offset := Vector3(0.20, 0.06, -0.18)
@export var bodycam_position_smooth := 35.0
@export var bodycam_rotation_smooth := 10.0
# Коэффициенты поворота вокруг X, Y, Z (наклон, поворот, крен).
@export var bodycam_rotation_strength := Vector3(0.18, 0.10, 0.25)
@export_range(0.0, 1.0, 0.05) var bodycam_aim_rotation_mult := 0.3
@export var bodycam_landing_drop := 0.015
@export var bodycam_landing_pitch := 1.5 # градусы
@export var bodycam_landing_return := 12.0
@export var bodycam_view_offset := Vector3(0.0, 0.15, -0.05)
# Дополнительное опускание объектива в приседе, в метрах.
@export_range(0.0, 0.30, 0.01) var bodycam_crouch_drop := 0.12
# Минимальный вынос объектива перед текущей костью груди (оси PLAYER).
@export_range(0.0, 0.60, 0.01) var bodycam_chest_clearance := 0.20
@export_range(0.0, 0.20, 0.01) var bodycam_run_clearance := 0.03

@export_group("Приседание")
@export var stand_height := 1.8
@export var crouch_height := 1.1
@export var crouch_smooth := 10.0

@export_group("Инерция камеры")
@export_range(0.0, 1.0, 0.05) var cam_lag_amount := 1.0
@export_range(1.0, 30.0, 0.5) var cam_lag_speed := 7.0
@export_range(0.0, 0.5, 0.01) var cam_lag_max := 0.22 # радианы
# При ADS камера почти сразу следует за управляющим направлением.
@export_range(0.0, 1.0, 0.05) var cam_lag_ads_strength := 0.15

@onready var head: Node3D = $Head
@onready var cam: Camera3D = $Head/Camera3D
@onready var col: CollisionShape3D = $CollisionShape3D
@onready var interact_ray: RayCast3D = $Head/Camera3D/InteractRay
@onready var flashlight: SpotLight3D = $Head/Flashlight

@onready var body_anim: AnimationPlayer = $CharacterModel/character/AnimationPlayer
@onready var anim_tree: AnimationTree = $CharacterModel/character/AnimationTree

var playback: AnimationNodeStateMachinePlayback
var tree_state := ""
var ground_blend := Vector2.ZERO
var jump_elapsed := 0.0
var jump_duration := 0.0
var tree_ready := false

var bodycam_skeleton: Skeleton3D
var bodycam_bone_idx := -1
var bodycam_reference_basis := Basis.IDENTITY
var bodycam_angles := Vector3.ZERO
var bodycam_initialized := false
var bodycam_landing := 0.0
var bodycam_was_grounded := false
var bodycam_prev_vertical_speed := 0.0
var bodycam_run_weight := 0.0

var cam_lag := Vector2.ZERO

const STAGE_HP := [80.0, 60.0, 40.0, 25.0, 12.0]
var max_hp := 100.0
var hp := 100.0
var stage := 0
var dead := false

var capsule: CapsuleShape3D
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var crouching := false
var sprinting := false
var body_in_air := false
var jump_motion_locked := false
var body_landing := false
var landing_ground_elapsed := 0.0
var landing_probe := KinematicCollision3D.new()
var measured_anim_speeds: Dictionary = {}
var hold_target: Node = null
var carried: Node3D = null
# Уровень шума: враги позже будут сравнивать его с расстоянием до игрока
var noise_level := 0.0
var aiming := false


func _ready() -> void:
	anim_tree.active = false
	capsule = col.shape as CapsuleShape3D
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	add_to_group("player")
	cam.position = cam_offset
	_make_animations_in_place()
	_setup_animation_tree()
	if tree_ready and bodycam_enabled:
		# Сначала применяем стартовую позу idle, затем калибруем оси крепления.
		anim_tree.advance(0.001)
		_init_bodycam()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := mouse_sens * (0.6 if aiming else 1.0)
		# Тело и руки получают новый угол сразу; объектив временно
		# компенсирует часть именно фактически применённого поворота.
		var yaw_step: float = -event.relative.x * sens
		var old_pitch := head.rotation.x
		rotate_y(yaw_step)
		head.rotate_x(-event.relative.y * sens)
		_clamp_look_pitch()
		var pitch_step := head.rotation.x - old_pitch
		var strength := cam_lag_amount * (cam_lag_ads_strength if aiming else 1.0)
		cam_lag -= Vector2(pitch_step, yaw_step) * strength
		cam_lag = cam_lag.limit_length(maxf(cam_lag_max, 0.0))
		_apply_camera_rotation()

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event.is_action_pressed("flashlight"):
		flashlight.visible = not flashlight.visible

	if event.is_action_pressed("interact"):
		if carried != null:
			_drop_body()
		else:
			_try_interact()
	if event is InputEventKey and event.pressed and event.keycode == KEY_K:
		take_damage(20.0)


# Ограничиваем управляющий угол. Небольшие эффекты Bodycam сохраняются.
func _clamp_look_pitch() -> void:
	head.rotation.x = clampf(
		head.rotation.x,
		deg_to_rad(-look_down_limit),
		deg_to_rad(look_up_limit)
	)


# Догоняем управляющее направление каждый кадр, а не только в физике.
func _process(delta: float) -> void:
	_update_look_lag(delta)
	_apply_camera_rotation()


func _physics_process(delta: float) -> void:
	_clamp_look_pitch()
	_update_crouch(delta)
	_move(delta)
	if tree_ready:
		_update_body_animation(delta)
		anim_tree.advance(delta)
	_update_bodycam(delta)
	_update_noise()
	_update_hold(delta)
	_update_carry()

func _update_crouch(delta: float) -> void:
	if Input.is_action_pressed("crouch"):
		crouching = true
	elif crouching and _can_stand():
		crouching = false

	var target_h := crouch_height if crouching else stand_height
	capsule.height = lerp(capsule.height, target_h, delta * crouch_smooth)
	col.position.y = capsule.height / 2.0

	# Резервный режим на случай отключения Bodycam или отсутствия кости.
	if not bodycam_enabled or not bodycam_initialized:
		head.position.y = capsule.height * 0.75


func _move(delta: float) -> void:
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if carried != null:
		input_dir.y = maxf(input_dir.y, 0.0)

	# Разрешаем прыжок только с места или строго вперёд.
	var can_jump_dir := absf(input_dir.x) <= 0.01 and input_dir.y <= 0.01
	var starting_jump := false
	if not is_on_floor():
		velocity.y -= gravity * delta
	else:
		jump_motion_locked = false
		if Input.is_action_just_pressed("jump") and not crouching and carried == null and can_jump_dir:
			velocity.y = jump_velocity
			starting_jump = true
			jump_motion_locked = true

	var dir := (global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
	sprinting = Input.is_action_pressed("sprint") and not crouching and input_dir.y < 0.0 and carried == null and not aiming

	# Сохраняем скорости основных направлений, плавно смешиваем диагонали.
	var speed := _ground_target_speed(input_dir)
	if carried != null:
		speed *= 0.55
	speed *= _speed_mult()
	if aiming:
		speed *= 0.6

	var accel := acceleration if is_on_floor() else air_control
	var horizontal := Vector2(velocity.x, velocity.z)
	var target := Vector2(dir.x, dir.z) * speed * input_dir.length()
	if starting_jump:
		# Фиксируем горизонтальное направление при отталкивании.
		# У прыжка с места нет горизонтального импульса.
		if input_dir.y < -0.01:
			var forward := -global_transform.basis.z
			var forward_2d := Vector2(forward.x, forward.z).normalized()
			horizontal = forward_2d * speed * absf(input_dir.y)
		else:
			horizontal = Vector2.ZERO
	elif not jump_motion_locked:
		horizontal = horizontal.move_toward(target, accel * delta * speed)
	# В воздухе после отталкивания сохраняем скорость, изменённую коллизиями.
	velocity.x = horizontal.x
	velocity.z = horizontal.y
	move_and_slide()


# Вес бокового направления в ромбе BlendSpace2D.
func _side_weight(dir: Vector2) -> float:
	var total := absf(dir.x) + absf(dir.y)
	return absf(dir.x) / total if total > 0.001 else 0.0


func _ground_target_speed(dir: Vector2) -> float:
	var side := _side_weight(dir)
	if sprinting and not crouching:
		return _natural_anim_speed("run") * sprint_speed_mult * lerpf(1.0, diagonal_sprint_mult, clampf(side * 2.0, 0.0, 1.0))
	if crouching:
		var longitudinal := _natural_anim_speed("crouch_walk" if dir.y <= 0.0 else "crouch_back")
		var lateral := _natural_anim_speed("crouch_left" if dir.x < 0.0 else "crouch_right")
		return lerpf(longitudinal, lateral, side)
	return lerpf(walk_forward_speed if dir.y <= 0.0 else walk_backward_speed, walk_right_speed, side)


func _natural_anim_speed(clip: String) -> float:
	# Одинаковый темп для обеих боковых анимаций ходьбы.
	if clip == "walk_left":
		clip = "walk_right"
	if auto_match_animation_speed and measured_anim_speeds.has(clip):
		return maxf(float(measured_anim_speeds[clip]), 0.1)

	var speed := walk_anim_speed
	match clip:
		"walk_back":
			speed = walk_back_anim_speed
		"walk_right":
			speed = walk_right_anim_speed
		"run":
			speed = run_anim_speed
		"crouch_walk":
			speed = crouch_anim_speed
		"crouch_back":
			speed = crouch_back_anim_speed
		"crouch_left":
			speed = crouch_side_anim_speed
		"crouch_right":
			speed = crouch_right_anim_speed
	return maxf(speed, 0.1)


# --- Нагрудная камера: поза кости -> позиция Head -> мягкий поворот Camera3D ---
func _init_bodycam() -> void:
	bodycam_skeleton = get_node_or_null("CharacterModel/character/SWAT/GeneralSkeleton") as Skeleton3D
	if bodycam_skeleton == null:
		push_warning("Bodycam: GeneralSkeleton not found; using fixed camera")
		return
	bodycam_bone_idx = bodycam_skeleton.find_bone(bodycam_bone)
	if bodycam_bone_idx < 0:
		for candidate in ["UpperChest", "Chest", "Spine", "Neck", "Head"]:
			bodycam_bone_idx = bodycam_skeleton.find_bone(candidate)
			if bodycam_bone_idx >= 0:
				break
	if bodycam_bone_idx < 0:
		push_warning("Bodycam: no chest bone found; using fixed camera")
		return
	var pose := _bodycam_local_pose()
	bodycam_reference_basis = pose.basis.orthonormalized()
	bodycam_initialized = true
	head.position = pose.origin + bodycam_mount_offset
	cam.position = cam_offset + head.basis.inverse() * bodycam_view_offset
	bodycam_was_grounded = is_on_floor()


func _bodycam_local_pose() -> Transform3D:
	# get_bone_global_pose() возвращает позу в пространстве Skeleton3D.
	# Преобразуем её в локальное пространство PLAYER, чтобы поворот мышью
	# не добавлялся повторно и не зависел от разворота импортированной модели.
	return global_transform.affine_inverse() * bodycam_skeleton.global_transform * bodycam_skeleton.get_bone_global_pose(bodycam_bone_idx)


func _update_bodycam(delta: float) -> void:
	if not bodycam_enabled or not bodycam_initialized:
		cam.position = cam_offset
		_apply_camera_rotation()
		return

	# Реальное движение крепления относительно позы idle.
	var pose := _bodycam_local_pose()
	var body_rotation := pose.basis.orthonormalized() * bodycam_reference_basis.inverse()
	var target_position := pose.origin + body_rotation * bodycam_mount_offset

	# Небольшая реакция крепления на фактическое приземление.
	var grounded := is_on_floor()
	if grounded and not bodycam_was_grounded and bodycam_prev_vertical_speed < -1.0:
		bodycam_landing = clampf(-bodycam_prev_vertical_speed / 4.0, 0.0, 2.0)
	bodycam_was_grounded = grounded
	bodycam_prev_vertical_speed = velocity.y
	target_position.y -= bodycam_landing * bodycam_landing_drop
	head.position = head.position.lerp(target_position, 1.0 - exp(-maxf(bodycam_position_smooth, 0.01) * delta))

	# Head остаётся управляемым мышью. Поворот корпуса добавляем только к камере.
	# Переводим относительный поворот в систему координат Head.
	var view_basis := head.basis.orthonormalized()
	var view_body_rotation := view_basis.inverse() * body_rotation * view_basis
	var angles := view_body_rotation.get_euler()
	var target_angles := Vector3(
		clampf(angles.x * bodycam_rotation_strength.x, -deg_to_rad(10.0), deg_to_rad(10.0)),
		clampf(angles.y * bodycam_rotation_strength.y, -deg_to_rad(6.0), deg_to_rad(6.0)),
		clampf(angles.z * bodycam_rotation_strength.z, -deg_to_rad(10.0), deg_to_rad(10.0))
	)
	target_angles.x -= deg_to_rad(bodycam_landing_pitch) * bodycam_landing
	if aiming:
		target_angles *= bodycam_aim_rotation_mult
	bodycam_angles = bodycam_angles.lerp(target_angles, 1.0 - exp(-maxf(bodycam_rotation_smooth, 0.01) * delta))
	bodycam_landing *= exp(-maxf(bodycam_landing_return, 0.01) * delta)

	# Плавность берём из уже сглаженной высоты капсулы.
	# Смещение вниз в осях PLAYER, независимо от наклона взгляда.
	var crouch_weight := clampf((stand_height - capsule.height) / maxf(stand_height - crouch_height, 0.001), 0.0, 1.0)
	var view_offset := bodycam_view_offset + Vector3.DOWN * bodycam_crouch_drop * crouch_weight
	cam.position = cam_offset + head.basis.inverse() * view_offset
	_apply_camera_rotation()
	_keep_camera_in_front(pose.origin, delta)


func _keep_camera_in_front(chest: Vector3, delta: float) -> void:
	# Проверяем текущую позицию кости, а не сглаженный Head.
	# Иначе при резком движении торс может догнать объектив.
	var body_basis: Basis = global_transform.basis.orthonormalized()
	var forward: Vector3 = -body_basis.z
	bodycam_run_weight = lerpf(bodycam_run_weight, 1.0 if sprinting else 0.0, 1.0 - exp(-12.0 * delta))
	var clearance: float = bodycam_chest_clearance + bodycam_run_clearance * bodycam_run_weight
	var chest_world: Vector3 = to_global(chest)
	var current_clearance: float = (cam.global_position - chest_world).dot(forward)
	var push: float = maxf(clearance - current_clearance, 0.0)
	if push <= 0.0001:
		return
	# Не проталкиваем дополнительное смещение сквозь внешнюю стену.
	var start: Vector3 = cam.global_position
	var desired: Vector3 = start + forward * push
	var query := PhysicsRayQueryParameters3D.create(start, desired, collision_mask, [get_rid()])
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_position: Vector3 = hit["position"]
		push = maxf(start.distance_to(hit_position) - 0.03, 0.0)
	cam.global_position = start + forward * push


func _apply_camera_rotation() -> void:
	# Компенсация yaw вокруг вертикали PLAYER, даже при взгляде вверх/вниз.
	# Pitch вокруг оси Head. Позицию объектива не изменяем.
	var head_basis := head.basis.orthonormalized()
	var lag_basis := head_basis.inverse() * Basis(Vector3.UP, cam_lag.y) * head_basis * Basis(Vector3.RIGHT, cam_lag.x)
	var tremor := 0.009 if stage >= 5 else (0.004 if stage == 4 else 0.0)
	var t := Time.get_ticks_msec() / 1000.0
	var tremor_angles := Vector3(
		sin(t * 11.0) * tremor + sin(t * 7.3) * tremor * 0.6,
		sin(t * 9.1) * tremor,
		0.0
	)
	var angles := bodycam_angles if bodycam_enabled and bodycam_initialized else Vector3.ZERO
	cam.basis = (lag_basis * Basis.from_euler(angles + tremor_angles)).orthonormalized()


func _update_noise() -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	if horizontal_speed < 0.2:
		noise_level = 0.0
	elif crouching:
		noise_level = 1.0
	elif sprinting:
		noise_level = 8.0
	else:
		noise_level = 4.0
	if carried != null and horizontal_speed > 0.2:
		noise_level = max(noise_level, 3.0)


func _try_interact() -> void:
	if not interact_ray.is_colliding():
		return
	var target := interact_ray.get_collider()
	if target and target.has_method("interact"):
		target.interact(self)

func _update_hold(delta: float) -> void:
	if carried != null: return
	if Input.is_action_pressed("interact") and interact_ray.is_colliding():
		var t := interact_ray.get_collider()
		if t and t.has_method("hold_interact"):
			hold_target = t
			t.hold_interact(self, delta)
			return
	if hold_target and is_instance_valid(hold_target) and hold_target.has_method("hold_cancel"):
		hold_target.hold_cancel()
	hold_target = null

func grab_body(b: Node3D) -> void:
	if carried != null:
		return
	carried = b
	b.being_carried = true


func _drop_body() -> void:
	carried.being_carried = false
	carried = null


func _update_carry() -> void:
	if carried == null:
		return
	# тело лежит перед игроком головой к нему, как будто мы держим его под руки
	var forward := -global_transform.basis.z
	carried.global_position = global_position + forward * 1.1 + Vector3(0, 0.3, 0)
	carried.rotation.y = rotation.y + PI

func take_damage(amount: float) -> void:
	if dead:
		return
	hp -= amount
	stage = 0
	for t in STAGE_HP:
		if hp <= t:
			stage += 1
	get_tree().call_group("hud", "set_damage_stage", stage)
	head.rotation.x += randf_range(0.02, 0.05)   # вздрагивание от попадания
	_clamp_look_pitch()
	if hp <= 0.0:
		dead = true
		get_tree().call_group("mission", "on_player_dead")


func _speed_mult() -> float:
	if stage >= 5:
		return 0.8
	if stage == 4:
		return 0.9
	return 1.0

func _can_stand() -> bool:
	var extra: float = stand_height - capsule.height
	if extra <= 0.01:
		return true
	# двигаем текущую капсулу вверх на недостающую высоту: если что-то мешает, встать нельзя
	return not test_move(global_transform, Vector3.UP * extra)

func _update_look_lag(delta: float) -> void:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or dead:
		cam_lag = Vector2.ZERO
		return
	if cam_lag_amount <= 0.0 or cam_lag_max <= 0.0:
		cam_lag = Vector2.ZERO
		return
	# Ограничиваем накопление и используем одинаковое затухание при любом FPS.
	var return_speed := maxf(cam_lag_speed, 0.01) * (2.0 if aiming else 1.0)
	cam_lag *= exp(-return_speed * delta)
	cam_lag = cam_lag.limit_length(cam_lag_max)
	if cam_lag.length_squared() < 0.00000001:
		cam_lag = Vector2.ZERO


func _update_body_animation(delta: float) -> void:
	jump_elapsed += delta
	if _update_jump_animation(delta):
		return

	var local_vel := global_transform.basis.inverse() * get_real_velocity()
	var dir := Vector2(local_vel.x, -local_vel.z)
	var speed := dir.length()
	var desired_state := "crouch" if crouching else ("sprint" if sprinting and speed > 0.15 and dir.y > 0.0 else "walk")
	var target := Vector2.ZERO
	var rate := 1.0

	if speed > 0.15:
		# L1-нормализация: диагонали лежат внутри ромба, без примеси idle.
		target = dir / (absf(dir.x) + absf(dir.y))
		var side := absf(target.x)
		if desired_state == "sprint":
			var blend := clampf(side * 2.0, 0.0, 1.0) * sprint_side_blend
			target = Vector2(signf(dir.x) * blend, 1.0 - blend)
			rate = speed / _natural_anim_speed("run")
		elif desired_state == "crouch":
			var forward_clip := "crouch_walk" if dir.y >= 0.0 else "crouch_back"
			var side_clip := "crouch_left" if dir.x < 0.0 else "crouch_right"
			rate = lerpf(speed / _natural_anim_speed(forward_clip), speed / _natural_anim_speed(side_clip), side)
		else:
			var forward_clip := "walk" if dir.y >= 0.0 else "walk_back"
			var side_rate := minf(speed / _natural_anim_speed("walk_right"), side_anim_max_speed)
			rate = lerpf(speed / _natural_anim_speed(forward_clip), side_rate, side)

	if tree_state != desired_state:
		ground_blend = target
	else:
		ground_blend = ground_blend.lerp(target, 1.0 - exp(-direction_blend_speed * delta))
	anim_tree.set("parameters/" + desired_state + "/motion/blend_position", ground_blend)
	anim_tree.set("parameters/" + desired_state + "/tempo/scale", maxf(rate, 0.01))
	_change_tree_state(desired_state)


func _change_tree_state(state_name: String) -> void:
	if tree_state == state_name:
		return
	if tree_state.is_empty():
		playback.start(state_name)
	else:
		playback.travel(state_name)
	tree_state = state_name


# Проверяем предстоящий контакт капсулы с полом, не меняя физику движения.
func _landing_is_near() -> bool:
	if velocity.y >= -0.1 or landing_lead_time <= 0.0:
		return false
	var t := landing_lead_time
	var motion := velocity * t + Vector3.DOWN * (0.5 * gravity * t * t)
	if not test_move(global_transform, motion, landing_probe, safe_margin, false, 4):
		return false
	for i in range(landing_probe.get_collision_count()):
		if landing_probe.get_normal(i).dot(up_direction) >= cos(floor_max_angle):
			return true
	return false


func _update_jump_animation(delta: float) -> bool:
	if not is_on_floor():
		if not body_in_air:
			body_in_air = true
			body_landing = false
			landing_ground_elapsed = 0.0
			if velocity.y > 0.0:
				# Одинаковая анимация отталкивания с места и при движении вперёд.
				_play_jump("jump_up")
			else:
				_play_jump("jump_loop")

		# При приближении к полу запускаем приземление, не дожидаясь контакта.
		if not body_landing and _landing_is_near():
			body_landing = true
			_play_jump("jump_down")

		if body_landing:
			return true
		if tree_state != "jump_loop":
			if velocity.y <= 0.0 or jump_elapsed >= jump_duration:
				_play_jump("jump_loop")
		return true

	if body_in_air:
		body_in_air = false
		landing_ground_elapsed = 0.0
		# Не перезапускаем уже начатое в воздухе приземление.
		if not body_landing:
			body_landing = true
			_play_jump("jump_down")
		return true

	if body_landing:
		landing_ground_elapsed += delta
		var real_vel := get_real_velocity()
		var moving := Vector2(real_vel.x, real_vel.z).length() > 0.5
		# При продолжении движения не держим персонажа в длинной позе посадки.
		if jump_elapsed < jump_duration and (not moving or landing_ground_elapsed < landing_move_recovery):
			return true
		body_landing = false
	return false


func _play_jump(clip: String) -> void:
	var length := body_anim.get_animation(clip + "/mixamo_com").length
	jump_elapsed = 0.0
	jump_duration = length
	anim_tree.set("parameters/" + clip + "/tempo/scale", 1.0)
	_change_tree_state(clip)


func _make_animations_in_place() -> void:
	for lib_name in body_anim.get_animation_library_list():
		# Не изменяем старые grip-позы и другие неиспользуемые библиотеки.
		if String(lib_name) not in BODY_CLIPS:
			continue
		var lib := body_anim.get_animation_library(lib_name)
		var new_lib := AnimationLibrary.new()

		for anim_name in lib.get_animation_list():
			var anim := lib.get_animation(anim_name).duplicate() as Animation

			if anim_name != "RESET":
				for track in range(anim.get_track_count()):
					if anim.track_get_type(track) != Animation.TYPE_POSITION_3D:
						continue
					var path := String(anim.track_get_path(track))
					if not path.ends_with(":Hips"):
						continue
					if anim.track_get_key_count(track) == 0:
						continue
					var start: Vector3 = anim.track_get_key_value(track, 0)
					if anim_name == "mixamo_com":
						_measure_anim_speed(String(lib_name), anim, track)
					for key in range(anim.track_get_key_count(track)):
						var pos: Vector3 = anim.track_get_key_value(track, key)
						pos.x = start.x
						pos.z = start.z
						anim.track_set_key_value(track, key, pos)

			new_lib.add_animation(anim_name, anim)

		body_anim.remove_animation_library(lib_name)
		body_anim.add_animation_library(lib_name, new_lib)


# Измеряем исходное перемещение таза до преобразования в In Place.
func _measure_anim_speed(clip: String, anim: Animation, track: int) -> void:
	if not auto_match_animation_speed:
		return
	if clip not in ["walk", "walk_back", "walk_right", "run", "crouch_walk", "crouch_back", "crouch_left", "crouch_right"]:
		return
	var count := anim.track_get_key_count(track)
	if count < 2:
		return
	var duration := anim.track_get_key_time(track, count - 1) - anim.track_get_key_time(track, 0)
	if duration <= 0.01:
		return

	var start: Vector3 = anim.track_get_key_value(track, 0)
	var finish: Vector3 = anim.track_get_key_value(track, count - 1)
	var displacement := finish - start
	var skel := get_node_or_null("CharacterModel/character/SWAT/GeneralSkeleton") as Skeleton3D
	if skel == null:
		return
	var hips := skel.find_bone("Hips")
	if hips < 0:
		return
	var parent_bone := skel.get_bone_parent(hips)
	if parent_bone >= 0:
		displacement = skel.get_bone_global_rest(parent_bone).basis * displacement

	# Нормализованные позиционные треки Godot умножает на motion_scale.
	displacement = skel.global_transform.basis * (displacement * skel.motion_scale)
	var speed := Vector2(displacement.x, displacement.z).length() / duration

	# У In Place нет надёжного перемещения. Не принимаем дрейф таза за шаг.
	if speed >= 0.4 and speed <= 8.0:
		measured_anim_speeds[clip] = speed

# Дерево строится после копирования библиотек. Сначала точки, затем треугольники.
func _setup_animation_tree() -> void:
	anim_tree.active = false
	body_anim.stop()
	for clip in BODY_CLIPS:
		var full_name: String = clip + "/mixamo_com"
		if not body_anim.has_animation(full_name):
			push_error("Missing animation: " + full_name)
			return
		body_anim.get_animation(full_name).loop_mode = Animation.LOOP_NONE if clip in ["jump_up", "jump_down"] else Animation.LOOP_LINEAR

	var sm := AnimationNodeStateMachine.new()
	var walk := _create_ground_space(["idle", "walk", "walk_back", "walk_left", "walk_right"], false)
	var crouch := _create_ground_space(["crouch_idle", "crouch_walk", "crouch_back", "crouch_left", "crouch_right"], false)
	var sprint := _create_ground_space(["run", "walk_left", "walk_right"], true)
	sm.add_node("walk", _with_tempo(walk), Vector2(250, 100))
	sm.add_node("crouch", _with_tempo(crouch), Vector2(250, 240))
	sm.add_node("sprint", _with_tempo(sprint), Vector2(250, -40))
	var jumps := ["jump_up", "jump_loop", "jump_down"]
	for i in range(jumps.size()):
		var clip: String = jumps[i]
		var node := AnimationNodeAnimation.new()
		node.animation = clip + "/mixamo_com"
		sm.add_node(clip, _with_tempo(node), Vector2(500, i * 130.0 - 80.0))

	# Прямые переходы, чтобы travel() не проходил через лишние состояния.
	var states := ["walk", "crouch", "sprint", "jump_up", "jump_loop", "jump_down"]
	for from_state in states:
		for to_state in states:
			if from_state == to_state:
				continue
			var transition := AnimationNodeStateMachineTransition.new()
			transition.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED
			transition.xfade_time = 0.12 if String(from_state).begins_with("jump_") or String(to_state).begins_with("jump_") else 0.2
			if to_state == "jump_down":
				transition.xfade_time = landing_blend_time
			sm.add_transition(from_state, to_state, transition)

	anim_tree.anim_player = anim_tree.get_path_to(body_anim)
	anim_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	anim_tree.tree_root = sm
	playback = anim_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	if playback == null:
		push_error("AnimationTree: playback not found")
		return
	anim_tree.set("parameters/walk/motion/blend_position", Vector2.ZERO)
	anim_tree.active = true
	_change_tree_state("walk")
	tree_ready = true


func _create_ground_space(clips: Array, is_sprint: bool) -> AnimationNodeBlendSpace2D:
	var space := AnimationNodeBlendSpace2D.new()
	space.auto_triangles = false
	# Одинаковая относительная фаза циклов с разной длительностью (Godot 4.7).
	space.sync_mode = AnimationNodeBlendSpace2D.SYNC_MODE_CYCLIC_MUTABLE
	var points := [Vector2(0, 1), Vector2(-1, 0), Vector2(1, 0)] if is_sprint else [Vector2.ZERO, Vector2(0, 1), Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0)]
	for i in range(clips.size()):
		var clip: String = clips[i]
		var node := AnimationNodeAnimation.new()
		node.animation = clip + "/mixamo_com"
		space.add_blend_point(node, points[i], -1, StringName(clip))
	if is_sprint:
		space.add_triangle(0, 1, 2)
	else:
		space.add_triangle(0, 1, 3)
		space.add_triangle(0, 1, 4)
		space.add_triangle(0, 2, 3)
		space.add_triangle(0, 2, 4)
	return space


func _with_tempo(motion: AnimationRootNode) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	tree.add_node("motion", motion, Vector2(0, 100))
	tree.add_node("tempo", AnimationNodeTimeScale.new(), Vector2(250, 100))
	tree.connect_node("tempo", 0, "motion")
	tree.connect_node("output", 0, "tempo")
	return tree
