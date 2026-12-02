extends CharacterBody3D

@export_group("Скорость")
@export var walk_speed := 3.5
@export var sprint_speed := 6.0
@export var crouch_speed := 1.8
@export var acceleration := 12.0
@export var air_control := 3.0
@export var jump_velocity := 4.0

@export_group("Камера")
@export var mouse_sens := 0.002
@export var cam_offset := Vector3.ZERO

@export_group("Приседание")
@export var stand_height := 1.8
@export var crouch_height := 1.1
@export var eye_stand := 1.28
@export var eye_crouch := 0.63
@export var crouch_smooth := 10.0

@onready var head: Node3D = $Head
@onready var cam: Camera3D = $Head/Camera3D
@onready var col: CollisionShape3D = $CollisionShape3D
@onready var ceiling: RayCast3D = $CeilingCheck
@onready var interact_ray: RayCast3D = $Head/Camera3D/InteractRay
@onready var flashlight: SpotLight3D = $Head/Flashlight
@onready var flashlight_spill: SpotLight3D = $Head/FlashlightSpill
@export_group("Фонарик и инерция камеры")
@export var cam_lag_amount := 1.0    # 1.0 = камера на старте поворота полностью отстаёт от рук
@export var cam_lag_speed := 7.0     # меньше = камера догоняет дольше
@export var cam_lag_max := 0.22      # мягкий предел, радианы     # как быстро камера догоняет
@export var light_shake := 1.0        # сила дрожи фонарика при ходьбе

@onready var body_anim: AnimationPlayer = $CharacterModel/character/AnimationPlayer

var look_delta := Vector2.ZERO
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
var bob_time := 0.0
var hold_target: Node = null
var carried: Node3D = null
# Уровень шума: враги позже будут сравнивать его с расстоянием до игрока
var noise_level := 0.0
var aiming := false


func _ready() -> void:
	capsule = col.shape as CapsuleShape3D
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	add_to_group("player")
	cam.position = cam_offset
	_make_animations_in_place()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := mouse_sens * (0.6 if aiming else 1.0)
		rotate_y(-event.relative.x * sens)
		head.rotate_x(-event.relative.y * sens)
		head.rotation.x = clamp(head.rotation.x, deg_to_rad(-85), deg_to_rad(85))
		look_delta += event.relative * sens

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


func _physics_process(delta: float) -> void:
	_update_crouch(delta)
	_move(delta)
	_update_body_animation()
	_update_look_lag(delta)
	_update_bob(delta)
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

	var target_eye := eye_crouch if crouching else eye_stand
	head.position.y = lerp(head.position.y, target_eye, delta * crouch_smooth)


func _move(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta
	elif Input.is_action_just_pressed("jump") and not crouching and carried == null:
		velocity.y = jump_velocity

	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if carried != null:
		input_dir.y = max(input_dir.y, 0.0)   # вперёд идти нельзя, только назад и боком
	var dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()

	sprinting = Input.is_action_pressed("sprint") and not crouching and input_dir.y < 0 and carried == null
	var speed := walk_speed
	if crouching:
		speed = crouch_speed
	elif sprinting:
		speed = sprint_speed
	if carried != null:
		speed *= 0.55
	speed *= _speed_mult()
	if aiming:
		speed *= 0.6

	sprinting = Input.is_action_pressed("sprint") and not crouching and input_dir.y < 0 and carried == null and not aiming

	var accel := acceleration if is_on_floor() else air_control
	velocity.x = move_toward(velocity.x, dir.x * speed, accel * delta * speed)
	velocity.z = move_toward(velocity.z, dir.z * speed, accel * delta * speed)
	move_and_slide()


func _update_bob(delta: float) -> void:
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var shake_mult: float = 1.0 + maxf(stage - 3, 0.0) * 0.6
	if is_on_floor() and horizontal_speed > 0.5:
		if body_anim.current_animation == "walk/mixamo_com" and body_anim.current_animation_length > 0.0:
			var phase := body_anim.current_animation_position / body_anim.current_animation_length
			bob_time += angle_difference(bob_time, phase * TAU)
		else:
			bob_time += delta * horizontal_speed * 2.2
		var amp: float = (0.012 if crouching else (0.04 if sprinting else 0.022)) * shake_mult
		if aiming:
			amp *= 0.3
			cam.position.y = cam_offset.y - absf(sin(bob_time)) * amp
			cam.position.x = cam_offset.x + cos(bob_time) * amp * 0.4
			cam.rotation.z = sin(bob_time) * 0.006 * shake_mult
	else:
		cam.position = cam.position.lerp(cam_offset, delta * (20.0 if aiming else 10.0))
		cam.rotation.z = lerp(cam.rotation.z, 0.0, delta * 10.0)
	# дрожь камеры, когда ранен тяжело
	var tremor := 0.0
	if stage == 4:
		tremor = 0.004
	elif stage >= 5:
		tremor = 0.009
	var t := Time.get_ticks_msec() / 1000.0
	cam.rotation.x = sin(t * 11.0) * tremor + sin(t * 7.3) * tremor * 0.6 + cam_lag.x
	cam.rotation.y = sin(t * 9.1) * tremor + cam_lag.y
	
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
	var lag_k := 0.35 if aiming else 1.0
	cam_lag += Vector2(look_delta.y, look_delta.x) * cam_lag_amount * lag_k
	look_delta = Vector2.ZERO
	# возврат без рывков, одинаковый на любом FPS
	cam_lag *= exp(-cam_lag_speed * delta)
	# мягкий предел вместо жёсткого обрезания
	cam_lag = Vector2(
		cam_lag_max * tanh(cam_lag.x / cam_lag_max),
		cam_lag_max * tanh(cam_lag.y / cam_lag_max))
	# дрожь фонарика при ходьбе
	var spd := Vector2(velocity.x, velocity.z).length()
	var k := clampf(spd / walk_speed, 0.0, 1.7) if is_on_floor() else 0.0
	var t := Time.get_ticks_msec() / 1000.0
	@warning_ignore("unused_variable")
	var shake := Vector3(
		sin(bob_time * 2.0) * 0.012 + sin(t * 23.0) * 0.003,
		cos(bob_time) * 0.015 + sin(t * 19.0) * 0.003,
		0.0) * k * light_shake

func _update_body_animation() -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	var anim: String

	if crouching:
		anim = "crouch_idle/mixamo_com"

	elif speed > 0.15:
		anim = "walk/mixamo_com"

	else:
		anim = "idle/mixamo_com"

	if body_anim.current_animation != anim:
		body_anim.play(anim, 0.2)

func _make_animations_in_place() -> void:
	for lib_name in body_anim.get_animation_library_list():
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

					for key in range(anim.track_get_key_count(track)):
						var pos: Vector3 = anim.track_get_key_value(track, key)

						pos.x = start.x
						pos.z = start.z

						anim.track_set_key_value(track, key, pos)

			new_lib.add_animation(anim_name, anim)

		body_anim.remove_animation_library(lib_name)
		body_anim.add_animation_library(lib_name, new_lib)
