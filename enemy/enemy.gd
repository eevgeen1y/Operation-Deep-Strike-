extends CharacterBody3D

enum State { PATROL, SUSPICIOUS, ALERT, SEARCH }

@export_group("Поиск тела")
@export var search_time := 30.0
@export var search_radius := 6.0

@export var hp := 100.0

var search_timer := 0.0
var search_center := Vector3.ZERO
var search_target := Vector3.ZERO
var point_timer := 0.0
var being_carried: bool = false

@export var patrol_points: Array[Marker3D] = []
@export var walk_speed := 2.0
@export var turn_speed := 5.0
@export var wait_at_point := 2.0

@export_group("Зрение")
@export var view_distance := 14.0
@export var view_half_angle := 55.0   # градусы, полный конус = 110
@export var detect_time := 1.5        # секунд на полное обнаружение вблизи

@export_group("Слух")
@export var hearing_multiplier := 1.0

@onready var head: Node3D = $Head
@export var lose_time := 4.0          # сколько секунд в тревоге без визуального контакта
@export var alert_speed := 3.5
@export_group("Тихое убийство")
@export var takedown_range := 1.8
@export var takedown_back_angle := 110.0   # враг должен смотреть от тебя минимум под таким углом
@export var hear_reaction := 0.7   # сколько секунд шум должен звучать, чтобы враг среагировал
var hear_timer := 0.0

@export_group("Стрельба")
@export var fire_rate := 0.9
@export var damage := 12.0
var fire_cd := 0.0

var dead := false

@onready var col: CollisionShape3D = $CollisionShape3D

var last_known_pos := Vector3.ZERO
var lost_timer := 0.0

var player: CharacterBody3D
var state := State.PATROL
var point_index := 0
var wait_timer := 0.0
var awareness := 0.0          # 0..1
var investigate_pos := Vector3.ZERO
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var omniscient := false   # в громком режиме знает, где игрок

func _ready() -> void:
	player = get_tree().get_first_node_in_group("player")
	add_to_group("enemies")


func _physics_process(delta: float) -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(
			"player"
		) as CharacterBody3D

		if player == null:
			return

	_update_senses(delta)

	match state:
		State.PATROL:
			_patrol(delta)
		State.SUSPICIOUS:
			_investigate(delta)
		State.ALERT:
			_alert(delta)
		State.SEARCH:
			_search(delta)

	if not is_on_floor():
		velocity.y -= gravity * delta
	move_and_slide()


# ---------- ЧУВСТВА ----------

func _update_senses(delta: float) -> void:
	if state == State.ALERT:
		return

	# Зрение: чем ближе игрок, тем быстрее нарастает обнаружение
	if _can_see_player():
		var dist := global_position.distance_to(player.global_position)
		var closeness: float = 1.0 - clampf(dist / view_distance, 0.0, 1.0)
		awareness += delta * (1.0 + closeness * 2.0) / detect_time
		investigate_pos = player.global_position
		if state == State.PATROL and awareness > 0.3:
			_set_state(State.SUSPICIOUS)
	else:
		awareness = max(awareness - delta * 0.3, 0.0)

		# Слух: шум должен звучать некоторое время, прежде чем враг отреагирует
	var flat_dist := Vector2(
		global_position.x - player.global_position.x,
		global_position.z - player.global_position.z).length()
	var heard: bool = player.noise_level > 0.0 and flat_dist < player.noise_level * hearing_multiplier
	if heard:
		hear_timer += delta
		if hear_timer >= hear_reaction:
			investigate_pos = player.global_position
			if state == State.PATROL:
				_set_state(State.SUSPICIOUS)
	else:
		hear_timer = max(hear_timer - delta, 0.0)

	if awareness >= 1.0:
		_set_state(State.ALERT)
	
		# Замечаем трупы
	if state != State.SEARCH:
		for b in get_tree().get_nodes_in_group("corpses"):
			if not b.being_carried and _can_see_body(b):
				_start_search(b.global_position)
				break


func _in_cone(target: Vector3) -> bool:
	var to_target := target - head.global_position
	if to_target.length() > view_distance:
		return false
	var forward := -global_transform.basis.z
	return rad_to_deg(forward.angle_to(to_target)) <= view_half_angle


func _ray_to(target: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(head.global_position, target)
	query.exclude = [get_rid()]
	query.collision_mask = 1   # трупы (слой 3) обзор не загораживают
	return get_world_3d().direct_space_state.intersect_ray(query)


func _can_see_player() -> bool:
	var target := player.global_position + Vector3.UP * 0.9
	if not _in_cone(target):
		return false
	var hit := _ray_to(target)
	return not hit.is_empty() and hit.collider == player


func _can_see_body(b: Node3D) -> bool:
	var target := b.global_position + Vector3.UP * 0.3
	return _in_cone(target) and _ray_to(target).is_empty()

# ---------- СОСТОЯНИЯ ----------

func _patrol(delta: float) -> void:
	if patrol_points.is_empty():
		_stop(delta)
		return

	var target := patrol_points[point_index].global_position
	if _move_towards(target, walk_speed, delta):
		_stop(delta)
		wait_timer += delta
		if wait_timer >= wait_at_point:
			wait_timer = 0.0
			point_index = (point_index + 1) % patrol_points.size()


func _investigate(delta: float) -> void:
	if _move_towards(investigate_pos, walk_speed * 1.4, delta):
		wait_timer += delta
		if wait_timer >= 3.0:        # осмотрелся и успокоился
			wait_timer = 0.0
			awareness = 0.0
			_set_state(State.PATROL)
	else:
		wait_timer = 0.0


func _alert(delta: float) -> void:
	if omniscient:
		_shoot(delta)
		last_known_pos = player.global_position
		var dist := global_position.distance_to(player.global_position)
		if dist > 7.0:
			_move_towards(last_known_pos, alert_speed, delta)
		else:
			_face(player.global_position, delta)
			_stop(delta)   # здесь позже будет стрельба
		return

	if _can_see_player():
		_shoot(delta)
		lost_timer = 0.0
		last_known_pos = player.global_position
		_face(player.global_position, delta)
		_stop(delta)
	else:
		lost_timer += delta
		_move_towards(last_known_pos, alert_speed, delta)
		if lost_timer >= lose_time:
			lost_timer = 0.0
			awareness = 0.5
			investigate_pos = last_known_pos
			_set_state(State.SUSPICIOUS)


func _set_state(new_state: State) -> void:
	if state == new_state:
		return

	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(
			"player"
		) as CharacterBody3D

	state = new_state

	if state == State.ALERT:

		if is_instance_valid(player):
			last_known_pos = player.global_position

		lost_timer = 0.0
		fire_cd = 0.8

		get_tree().call_group("mission", "on_alert")

	print("Враг: ", State.keys()[state])


# ---------- ДВИЖЕНИЕ ----------

# Возвращает true, когда дошли до цели
func _move_towards(target: Vector3, speed: float, delta: float) -> bool:
	var to := target - global_position
	to.y = 0.0
	if to.length() < 0.4:
		_stop(delta)
		return true
	var dir := to.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_face(target, delta)
	return false


func _stop(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 10.0 * delta)
	velocity.z = move_toward(velocity.z, 0.0, 10.0 * delta)


func _face(target: Vector3, delta: float) -> void:
	var d := target - global_position
	d.y = 0.0
	if d.length() < 0.01:
		return
	var want := atan2(-d.x, -d.z)
	rotation.y = lerp_angle(rotation.y, want, turn_speed * delta)

# ---------- ТИХОЕ УБИЙСТВО ----------

func interact(by: Node3D) -> void:
	if dead:
		if by.has_method("grab_body"):
			by.grab_body(self)
		return
		
	if state == State.ALERT:
		print("Нельзя: враг в тревоге")
		return

	var to_player := by.global_position - global_position
	to_player.y = 0.0
	if to_player.length() > takedown_range:
		print("Нельзя: слишком далеко")
		return

	# Враг смотрит вдоль -Z. Если игрок сзади, угол между "вперёд" и направлением на игрока большой
	var forward := -global_transform.basis.z
	if rad_to_deg(forward.angle_to(to_player)) < takedown_back_angle:
		print("Нельзя: нужно подойти сзади")
		return

	_die()


func _die() -> void:
	dead = true
	set_physics_process(false)
	add_to_group("corpses")
	collision_layer = 4   # слой 3: игрок сквозь труп проходит, луч E его видит
	collision_mask = 0
	velocity = Vector3.ZERO
	print("Враг убит")
	remove_from_group("enemies")

	# Падает лицом вниз
	var tween := create_tween().set_parallel(true)
	tween.tween_property(self, "rotation:x", deg_to_rad(-90.0), 0.5)
	tween.tween_property(self, "position:y", position.y + 0.3, 0.5)

func force_alert() -> void:
	if dead:
		return
	omniscient = true
	awareness = 1.0
	_set_state(State.ALERT)
	
func _start_search(pos: Vector3) -> void:
	search_center = pos
	search_target = pos
	search_timer = 0.0
	wait_timer = 0.0
	point_timer = 0.0
	_set_state(State.SEARCH)
	get_tree().call_group("hud", "show_banner", "ТЕЛО ОБНАРУЖЕНО", 2.0)


func _search(delta: float) -> void:
	search_timer += delta
	if search_timer >= search_time:
		force_alert()   # переведёт миссию в громкий режим
		return

	point_timer += delta
	if _move_towards(search_target, walk_speed * 1.2, delta):
		wait_timer += delta
	if wait_timer >= 1.5 or point_timer >= 5.0:   # осмотрелся или застрял
		wait_timer = 0.0
		point_timer = 0.0
		search_target = search_center + Vector3(
			randf_range(-search_radius, search_radius), 0.0,
			randf_range(-search_radius, search_radius))

func _shoot(delta: float) -> void:
	fire_cd -= delta
	if fire_cd > 0.0 or not _can_see_player():
		return
	fire_cd = fire_rate
	var dist := global_position.distance_to(player.global_position)
	var chance := clampf(0.8 - dist * 0.04, 0.15, 0.8)
	if player.crouch_active:
		chance *= 0.7
	if randf() < chance:
		player.take_damage(damage)

func take_damage(amount: float, silent := false) -> void:
	if dead:
		return
	hp -= amount
	if hp <= 0.0:
		_die()
		return
	if silent:
		# тихое ранение: враг насторожился и идёт к тебе, но тревогу не поднимает
		awareness = maxf(awareness, 0.6)
		investigate_pos = player.global_position
		if state == State.PATROL:
			_set_state(State.SUSPICIOUS)
	else:
		force_alert()


func hear_shot(pos: Vector3, radius: float) -> void:
	if dead or state == State.ALERT:
		return
	if global_position.distance_to(pos) <= radius:
		investigate_pos = pos
		if state != State.SEARCH:
			_set_state(State.SUSPICIOUS)
