extends AnimationTree

@export_group("Movement")
@export var walk_speed: float = 3.0
@export var run_speed: float = 5.5
@export var crouch_speed: float = 1.5
@export var blend_speed: float = 10.0
@export_group("In Place")
@export var in_place: bool = true

var skeleton: Skeleton3D
var hips_index: int = -1
var hips_rest: Vector3

@export_group("Transitions")
@export var crouch_transition: float = 0.25
@export var jump_transition: float = 0.1
@export var land_transition: float = 0.2

var player: CharacterBody3D
var source: AnimationPlayer
var playback: AnimationNodeStateMachinePlayback

var standing_blend: Vector2 = Vector2.ZERO
var crouch_blend: Vector2 = Vector2.ZERO


func _ready() -> void:
	active = false

	# Находим главного героя
	var node: Node = get_parent()

	while node != null:
		if node is CharacterBody3D:
			player = node as CharacterBody3D
			break

		node = node.get_parent()

	source = get_node_or_null(anim_player) as AnimationPlayer

	if player == null or source == null:
		push_error("Body Animation: Player or AnimationPlayer not found")
		set_physics_process(false)
		return

	# Создаём дерево анимаций
	setup_in_place()
	setup_animation_loops()
	setup_animation_tree()

	callback_mode_process = \
		AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL

	active = true

	playback = get("parameters/playback") \
		as AnimationNodeStateMachinePlayback

	playback.start("standing")


func create_animation(animation_name: String) -> AnimationNodeAnimation:
	var animation := AnimationNodeAnimation.new()

	animation.animation = StringName(
		animation_name + "/mixamo_com"
	)

	return animation


func setup_animation_tree() -> void:
	var machine := AnimationNodeStateMachine.new()

	# Ходьба и бег
	var standing := AnimationNodeBlendSpace2D.new()

	standing.min_space = Vector2(-1, -1)
	standing.max_space = Vector2(1, 2)
	standing.auto_triangles = true

	standing.add_blend_point(
		create_animation("idle"), Vector2(0, 0)
	)

	standing.add_blend_point(
		create_animation("walk"), Vector2(0, 1)
	)

	standing.add_blend_point(
		create_animation("walk_back"), Vector2(0, -1)
	)

	standing.add_blend_point(
		create_animation("walk_left"), Vector2(-1, 0)
	)

	standing.add_blend_point(
		create_animation("walk_right"), Vector2(1, 0)
	)

	standing.add_blend_point(
		create_animation("run"), Vector2(0, 2)
	)

	# Движение в приседе
	var crouch := AnimationNodeBlendSpace2D.new()

	crouch.min_space = Vector2(-1, -1)
	crouch.max_space = Vector2(1, 1)
	crouch.auto_triangles = true

	crouch.add_blend_point(
		create_animation("crouch_idle"), Vector2(0, 0)
	)

	crouch.add_blend_point(
		create_animation("crouch_walk"), Vector2(0, 1)
	)

	crouch.add_blend_point(
		create_animation("crouch_back"), Vector2(0, -1)
	)

	crouch.add_blend_point(
		create_animation("crouch_left"), Vector2(-1, 0)
	)

	crouch.add_blend_point(
		create_animation("crouch_right"), Vector2(1, 0)
	)

	# Добавляем состояния
	machine.add_node(
		"standing", standing, Vector2(250, 100)
	)

	machine.add_node(
		"crouch", crouch, Vector2(500, 100)
	)

	machine.add_node(
		"jump_up",
		create_animation("jump_up"),
		Vector2(250, 300)
	)

	machine.add_node(
		"jump_down",
		create_animation("jump_down"),
		Vector2(500, 300)
	)

	# Переходы
	add_connection(
		machine, "standing", "crouch", crouch_transition
	)

	add_connection(
		machine, "crouch", "standing", crouch_transition
	)

	add_connection(
		machine, "standing", "jump_up", jump_transition
	)

	add_connection(
		machine, "crouch", "jump_up", jump_transition
	)

	add_connection(
		machine, "jump_up", "jump_down", jump_transition
	)

	add_connection(
		machine, "jump_down", "standing", land_transition
	)

	add_connection(
		machine, "jump_down", "crouch", land_transition
	)

	add_connection(
		machine, "jump_down", "jump_up", jump_transition
	)

	tree_root = machine


func add_connection(
	machine: AnimationNodeStateMachine,
	from_state: StringName,
	to_state: StringName,
	fade: float
) -> void:

	var transition := AnimationNodeStateMachineTransition.new()

	transition.xfade_time = fade
	transition.reset = true

	transition.switch_mode = \
		AnimationNodeStateMachineTransition.SWITCH_MODE_IMMEDIATE

	transition.advance_mode = \
		AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED

	machine.add_transition(
		from_state, to_state, transition
	)


func _physics_process(delta: float) -> void:

	if player == null or playback == null:
		return

	# Реальное движение персонажа
	var local_velocity: Vector3 = (
		player.global_transform.basis.orthonormalized().inverse()
		* player.get_real_velocity()
	)

	var movement := Vector2(
		local_velocity.x,
		-local_velocity.z
	)

	var speed: float = movement.length()

	# Получаем состояние непосредственно от игрока
	var sprinting: bool = bool(
		player.call("is_sprint_active")
	)

	var health_multiplier: float = float(
		player.call("get_movement_health_multiplier")
	)

	health_multiplier = maxf(
		health_multiplier,
		0.01
	)

	# Скорости с учётом ранений
	var actual_walk_speed: float = (
		float(player.get("walk_speed")) *
		health_multiplier
	)

	var actual_run_speed: float = (
		float(player.get("run_speed")) *
		health_multiplier
	)

	var actual_crouch_speed: float = (
		float(player.get("crouch_speed")) *
		health_multiplier
	)

	# Направление движения
	var direction := Vector2.ZERO

	if speed > 0.05:

		direction = movement.normalized()

		direction /= maxf(
			absf(direction.x) +
			absf(direction.y),
			1.0
		)

	# Ходьба
	var target_standing: Vector2 = (
		direction * clampf(
			speed / maxf(actual_walk_speed, 0.001),
			0.0,
			1.0
		)
	)

	# Бег определяется состоянием спринта,
	# а не скоростью здорового персонажа
	if sprinting and direction.y > 0.1:

		var run_weight: float = clampf(
			(speed - actual_walk_speed) /
			maxf(
				actual_run_speed - actual_walk_speed,
				0.001
			),
			0.0,
			1.0
		)

		target_standing = target_standing.lerp(
			Vector2(0.0, 2.0),
			run_weight
		)

	# Движение в приседе
	var target_crouch: Vector2 = (
		direction * clampf(
			speed / maxf(actual_crouch_speed, 0.001),
			0.0,
			1.0
		)
	)

	# Плавные переходы
	var weight: float = (
		1.0 - exp(-blend_speed * delta)
	)

	standing_blend = standing_blend.lerp(
		target_standing,
		weight
	)

	crouch_blend = crouch_blend.lerp(
		target_crouch,
		weight
	)

	set(
		"parameters/standing/blend_position",
		standing_blend
	)

	set(
		"parameters/crouch/blend_position",
		crouch_blend
	)

	update_state()

	# Скорость проигрывания анимации
	var animation_speed: float = 1.0

	var current: StringName = playback.get_current_node()

	if player.is_on_floor():
		if current in [&"standing", &"crouch"]:

			var reference_speed: float = (
				actual_crouch_speed
				if current == &"crouch"
				else actual_walk_speed
			)

			var moving_weight: float = clampf(
				speed / maxf(reference_speed, 0.001),
				0.0,
				1.0
			)

			animation_speed = lerpf(
				1.0,
				health_multiplier,
				moving_weight
			)

	advance(delta * animation_speed)

	apply_in_place()

func update_state() -> void:
	var current: StringName = playback.get_current_node()

	var crouching: bool = bool(
		player.get("crouch_active")
	)

	# Персонаж находится в воздухе
	if not player.is_on_floor():
		if current != &"jump_up":
			playback.travel("jump_up")

		return

	# Персонаж приземлился
	if current == &"jump_up":
		playback.travel("jump_down")
		return

	# Ждём окончания приземления
	if current == &"jump_down":
		if playback.get_current_play_position() < \
			playback.get_current_length() - 0.01:
			return

	# Обычное движение
	var target: StringName = &"standing"

	if crouching:
		target = &"crouch"

	if current != target:
		playback.travel(target)

func setup_in_place() -> void:
	var body := player.get_node_or_null("BodyModel")

	if body == null:
		return

	skeleton = body.find_child(
		"GeneralSkeleton", true, false
	) as Skeleton3D

	if skeleton == null:
		push_warning("Body skeleton not found")
		return

	# Автоматически находим кость таза
	for i in range(skeleton.get_bone_count()):
		var bone_name: String = String(
			skeleton.get_bone_name(i)
		).to_lower()

		if bone_name.ends_with("hips") \
			or bone_name.ends_with("pelvis"):

			hips_index = i
			break

	if hips_index == -1:
		push_warning("Hips bone not found")
		return

	hips_rest = skeleton.get_bone_global_rest(
		hips_index
	).origin

	print("In Place enabled: ",
		skeleton.get_bone_name(hips_index))


func apply_in_place() -> void:
	if not in_place:
		return

	if skeleton == null or hips_index == -1:
		return

	var pose: Transform3D = \
		skeleton.get_bone_global_pose(hips_index)

	var world_position: Vector3 = \
		skeleton.to_global(pose.origin)

	var rest_position: Vector3 = \
		skeleton.to_global(hips_rest)

	# Убираем горизонтальное перемещение
	world_position.x = rest_position.x
	world_position.z = rest_position.z

	# Вертикальное движение сохраняем
	pose.origin = skeleton.to_local(world_position)

	skeleton.set_bone_global_pose(
		hips_index, pose
	)

func setup_animation_loops() -> void:
	var looped_animations = [
		"idle",
		"walk",
		"walk_back",
		"walk_left",
		"walk_right",
		"run",
		"crouch_idle",
		"crouch_walk",
		"crouch_back",
		"crouch_left",
		"crouch_right",
		"jump_loop"
	]

	for animation_name in source.get_animation_list():
		var animation := source.get_animation(animation_name)
		var library_name := String(animation_name).get_slice("/", 0)

		if library_name in looped_animations:
			animation.loop_mode = Animation.LOOP_LINEAR
		else:
			animation.loop_mode = Animation.LOOP_NONE

		print(
			animation_name,
			" | Loop: ",
			animation.loop_mode == Animation.LOOP_LINEAR
		)

	for name in looped_animations:
		if not source.has_animation(name + "/mixamo_com"):
			push_warning("Missing animation: " + name)
