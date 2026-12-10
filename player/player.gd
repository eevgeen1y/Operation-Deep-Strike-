extends CharacterBody3D

@export_group("Health")
@export var max_hp: float = 100.0

@export_group("Injury")
@export var injured_speed_multiplier: float = 0.6
@export var injured_acceleration_multiplier: float = 0.45

var hp: float = 100.0
var dead: bool = false

@export_group("Movement")
@export var walk_speed: float = 3.0
@export var run_speed: float = 5.5
@export var jump_velocity: float = 4.0
@export var acceleration: float = 15.0
@export var aim_speed: float = 1.5

@export_group("Crouch")
@export var crouch_speed: float = 1.5
@export var crouch_height: float = 1.2

@onready var crouch_collision: CollisionShape3D = $CollisionShape3D

var crouch_capsule: CapsuleShape3D
var standing_height: float
var capsule_bottom: float
var crouch_active: bool = false

var noise_level: float = 0.0

var clearance_shape := CapsuleShape3D.new()

@export_group("Movement Inertia")
@export var ground_acceleration: float = 9.0
@export var ground_deceleration: float = 14.0
@export var direction_change_speed: float = 16.0
@export var air_acceleration: float = 3.0

@export_group("Camera")
@export var sensitivity: float = 0.002
@export var max_look_down: float = 55.0
@export var max_look_up: float = 85.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/RecoilPivot/Camera3D
@onready var recoil_pivot: Node3D = $Head/RecoilPivot

@export_group("Body Dragging")
@export var drag_distance: float = 1.1
@export var drag_follow_speed: float = 8.0
@export_flags_3d_physics var drag_ground_mask: int = 1

var carried: Node3D = null
var drag_ground_offset: float = 0.0


func _ready():
	add_to_group("player")

	camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	setup_crouch()

	hp = max_hp
	call_deferred("update_damage_hud")


# ---------- INPUT ----------

func _unhandled_input(event):

	if dead:
		return

	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if event is InputEventMouseButton:
		if event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			rotate_y(-event.screen_relative.x * sensitivity)

			head.rotate_x(
				-event.screen_relative.y * sensitivity
			)

			head.rotation.x = clampf(
				head.rotation.x,
				deg_to_rad(-max_look_down),
				deg_to_rad(max_look_down)
			)


# ---------- MOVEMENT ----------

func _physics_process(delta):

	if dead:
		return

	if not is_on_floor():
		velocity += get_gravity() * delta

	if Input.is_action_just_pressed("jump") \
		and is_on_floor() and not crouch_active:

		velocity.y = jump_velocity

	var speed: float = walk_speed

	if Input.is_action_pressed("aim"):
		speed = aim_speed

	elif is_sprint_active():
		speed = run_speed

	var input_dir := Input.get_vector(
		"move_left",
		"move_right",
		"move_forward",
		"move_back"
	)

	var direction := transform.basis * Vector3(
		input_dir.x, 0, input_dir.y
	)

	if crouch_active:
		speed = crouch_speed

	# Снижение скорости при ранениях
	speed *= lerpf(
		injured_speed_multiplier,
		1.0,
		get_health_ratio()
	)

	update_horizontal_velocity(direction * speed, delta)

	move_and_slide()
	_update_carry(delta)
	update_crouch()


# ---------- MOVEMENT INERTIA ----------

func update_horizontal_velocity(
	target_velocity: Vector3,
	delta: float
) -> void:

	var horizontal := Vector3(
		velocity.x, 0.0, velocity.z
	)

	var rate: float = ground_acceleration

	var braking: bool = false

	if not is_on_floor():

		rate = air_acceleration

	elif target_velocity.length() < 0.01:

		rate = ground_deceleration

	elif horizontal.length() > 0.1:

		var alignment: float = horizontal.normalized().dot(
			target_velocity.normalized()
		)

		if alignment < 0.75:

			rate = direction_change_speed

		elif horizontal.length() > target_velocity.length():

			rate = ground_deceleration
			braking = true

	# Ранения влияют на ускорение и координацию,
	# но не затягивают переход с бега на ходьбу.
	if not braking:

		rate *= lerpf(
			injured_acceleration_multiplier,
			1.0,
			get_health_ratio()
		)

	horizontal = horizontal.move_toward(
		target_velocity,
		rate * delta
	)

	velocity.x = horizontal.x
	velocity.z = horizontal.z

# ---------- CROUCH ----------

func setup_crouch() -> void:

	crouch_collision.shape = crouch_collision.shape.duplicate()

	crouch_capsule = crouch_collision.shape as CapsuleShape3D

	standing_height = crouch_capsule.height

	capsule_bottom = (
		crouch_collision.position.y -
		standing_height * 0.5
	)

	crouch_height = clampf(
		crouch_height,
		crouch_capsule.radius * 2.0,
		standing_height
	)


func can_stand_up() -> bool:

	var radius: float = crouch_capsule.radius

	clearance_shape.radius = radius

	clearance_shape.height = (
		standing_height -
		crouch_height +
		radius * 2.0
	)

	var center: Vector3 = crouch_collision.position

	center.y = capsule_bottom + (
		standing_height + crouch_height
	) * 0.5 - radius

	var query := PhysicsShapeQueryParameters3D.new()

	query.shape = clearance_shape

	query.transform = Transform3D(
		global_transform.basis,
		to_global(center)
	)

	query.exclude = [get_rid()]
	query.collision_mask = collision_mask
	query.collide_with_bodies = true
	query.collide_with_areas = false

	var result = get_world_3d().direct_space_state.intersect_shape(
		query, 1
	)

	return result.is_empty()


func update_crouch() -> void:

	var wants_crouch: bool = Input.is_action_pressed("crouch")

	if wants_crouch and is_on_floor():
		crouch_active = true

	elif not wants_crouch and crouch_active:
		if can_stand_up():
			crouch_active = false

	var target_height: float = (
		crouch_height if crouch_active
		else standing_height
	)

	crouch_capsule.height = target_height

	crouch_collision.position.y = (
		capsule_bottom + target_height * 0.5
	)


func get_crouch_drop() -> float:

	if crouch_active:
		return standing_height - crouch_height

	return 0.0


# ---------- HEALTH ----------

func get_health_ratio() -> float:

	return clampf(
		hp / maxf(max_hp, 0.001),
		0.0,
		1.0
	)


func take_damage(amount: float) -> void:

	if dead or amount <= 0.0:
		return

	var previous_hp: float = hp

	hp = maxf(hp - amount, 0.0)

	var actual_damage: float = previous_hp - hp
	
	get_tree().call_group(
		"bodycam_fx",
		"add_hit_impulse",
		clampf(amount / 25.0, 0.2, 1.2)
	)

	# Реакция камеры на попадание
	if recoil_pivot.has_method("play_damage"):

		recoil_pivot.call(
			"play_damage",
			actual_damage / maxf(max_hp, 0.001)
		)

		print("CAMERA DAMAGE REACTION STARTED")

	else:
		print("ERROR: play_damage not found")

	update_damage_hud()

	print("PLAYER HP: ", hp, " / ", max_hp)

	if hp <= 0.0:
		die()


func heal(amount: float) -> void:

	if dead or amount <= 0.0:
		return

	hp = minf(hp + amount, max_hp)

	update_damage_hud()


# ---------- HEALTH HUD ----------

func update_damage_hud() -> void:

	var hud := get_tree().get_first_node_in_group("hud")

	print("HUD FOUND: ", hud)

	# Обновляем повреждения объектива
	if hud != null:

		if hud.has_method("set_health"):

			hud.call("set_health", hp, max_hp)

			print("HUD HEALTH UPDATED")

		else:
			print("ERROR: set_health not found")

	else:
		print("ERROR: HUD not found")

	# Обновляем нестабильность камеры
	if recoil_pivot.has_method("set_health_ratio"):

		recoil_pivot.call(
			"set_health_ratio",
			get_health_ratio()
		)

		print("CAMERA HEALTH RATIO: ", get_health_ratio())

	else:
		print("ERROR: set_health_ratio not found")


# ---------- DEATH ----------

func die() -> void:

	if dead:
		return

	dead = true
	hp = 0.0
	velocity = Vector3.ZERO
	noise_level = 0.0

	update_damage_hud()

	# Запускаем падение камеры
	$DeathCamera.play_death()

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# Завершаем миссию
	get_tree().call_group(
		"mission",
		"on_player_dead"
	)

	print("PLAYER DEAD")

func is_sprint_active() -> bool:

	return (
		not dead
		and is_physics_processing()
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		and Input.is_action_pressed("sprint")
		and Input.is_physical_key_pressed(KEY_SHIFT)
		and not Input.is_action_pressed("aim")
		and not Input.is_action_pressed("crouch")
		and not crouch_active
	)

func get_movement_health_multiplier() -> float:

	return lerpf(
		injured_speed_multiplier,
		1.0,
		get_health_ratio()
	)

func grab_body(body: Node3D) -> void:
	if not is_instance_valid(body):
		return

	if carried == body:
		_drop_body()
		return

	if is_instance_valid(carried):
		return

	carried = body
	carried.set("being_carried", true)

	drag_ground_offset = 0.0

	var ground := get_drag_ground(body.global_position)

	if not ground.is_empty():
		drag_ground_offset = (
			body.global_position.y - ground.position.y
		)


func _drop_body() -> void:
	if is_instance_valid(carried):
		carried.set("being_carried", false)

	carried = null


func _update_carry(delta: float) -> void:
	if not is_instance_valid(carried):
		carried = null
		return

	# Направление персонажа без наклона камеры
	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()

	# Тело находится перед персонажем
	var target := global_position + forward * drag_distance

	# Определяем высоту пола
	var ground := get_drag_ground(target)

	if ground.is_empty():
		return

	target.y = ground.position.y + drag_ground_offset

	# Плавное перемещение тела
	var motion := (
		target - carried.global_position
	) * (1.0 - exp(-drag_follow_speed * delta))

	if carried is CharacterBody3D:
		carried.move_and_collide(motion)
	else:
		carried.global_position += motion


func get_drag_ground(point: Vector3) -> Dictionary:
	var excluded: Array[RID] = [get_rid()]

	if carried is CollisionObject3D:
		excluded.append(carried.get_rid())

	var query := PhysicsRayQueryParameters3D.create(
		point + Vector3.UP * 2.0,
		point - Vector3.UP * 3.0,
		drag_ground_mask,
		excluded
	)

	return get_world_3d().direct_space_state.intersect_ray(
		query
	)
