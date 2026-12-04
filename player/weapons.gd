extends Node

const GUNS := {
	"knife": {"name": "Нож", "melee": true, "damage": 50.0, "range": 1.8,
		"rate": 0.7, "mag": 0, "mags": 0, "reload": 0.0, "auto": false,
		"spread": 0.0, "recoil": 0.0, "loud_radius": 0.0, "loud": false},
	"pistol": {"name": "Пистолет", "melee": false, "damage": 34.0, "range": 100.0,
		"rate": 0.28, "mag": 12, "mags": 4, "reload": 1.4, "auto": false,
		"spread": 0.008, "recoil": 0.018, "loud_radius": 35.0, "loud": true},
	"pistol_s": {"name": "Пистолет (глушитель)", "melee": false, "damage": 26.0, "range": 100.0,
		"rate": 0.3, "mag": 10, "mags": 4, "reload": 1.5, "auto": false,
		"spread": 0.008, "recoil": 0.012, "loud_radius": 10.0, "loud": false},
	"rifle": {"name": "Автомат", "melee": false, "damage": 24.0, "range": 100.0,
		"rate": 0.1, "mag": 30, "mags": 4, "reload": 2.3, "auto": true,
		"spread": 0.016, "recoil": 0.022, "loud_radius": 50.0, "loud": true},
}
const ORDER := ["knife", "pistol", "pistol_s", "rifle"]

@onready var player: CharacterBody3D = get_parent()
@onready var head: Node3D = player.get_node("Head")
@onready var cam: Camera3D = player.get_node("Head/Camera3D")

var ammo := {}
var current := "knife"
var fire_cd := 0.0
var reloading := false
var reload_left := 0.0
var recoil_accum := 0.0
var fps_rig: Node


func _ready() -> void:
	for id in ORDER:
		var spares: Array[int] = []
		for i in int(GUNS[id]["mags"]):
			spares.append(int(GUNS[id]["mag"]))
		ammo[id] = {"mag": int(GUNS[id]["mag"]), "spares": spares}
	await get_tree().process_frame
	fps_rig = player.find_child("FPSRig", true, false)
	_update_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var idx: int = event.keycode - KEY_1
		if idx >= 0 and idx < ORDER.size():
			_switch(ORDER[idx])
	if event.is_action_pressed("reload"):
		_start_reload()


func _process(delta: float) -> void:
	fire_cd -= delta

	# возврат камеры после отдачи
	var back: float = recoil_accum * minf(delta * 6.0, 1.0)
	recoil_accum -= back
	head.rotation.x -= back

	_update_aim()

	if reloading:
		reload_left -= delta
		if reload_left <= 0.0:
			_finish_reload()
		return

	if player.dead or player.carried != null:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or fire_cd > 0.0:
		return

	var w: Dictionary = GUNS[current]
	var wants: bool = Input.is_action_pressed("fire") if w["auto"] else Input.is_action_just_pressed("fire")
	if wants:
		_fire()


func _switch(id: String) -> void:
	if id == current:
		return
	current = id
	reloading = false
	fire_cd = 0.25
	get_tree().call_group("arms", "on_switch", id)
	_update_hud()


func _fire() -> void:
	var use_fps_rig: bool = current == "rifle" and is_instance_valid(fps_rig) and fps_rig.has_method("get_fire_basis")
	if use_fps_rig and fps_rig.has_method("can_fire") and not bool(fps_rig.call("can_fire")):
		return
	var w: Dictionary = GUNS[current]
	fire_cd = w["rate"]

	if w["melee"]:
		var fwd: Vector3 = cam.global_transform.basis * Vector3(0, 0, -1)
		_apply_hit(_cast(fwd, w["range"]), w["damage"], true)
		get_tree().call_group("arms", "on_melee")
		return

	var a: Dictionary = ammo[current]
	if a["mag"] <= 0:
		if a["spares"].is_empty():
			get_tree().call_group("weapon_audio", "on_dry_fire")
		_start_reload()
		return
	a["mag"] -= 1

	# разброс: хуже на бегу и при тяжёлом ранении, лучше в приседе
	var spread: float = w["spread"]
	var speed: float = Vector2(player.velocity.x, player.velocity.z).length()
	spread *= 1.0 + minf(speed / 3.0, 1.5)
	spread *= 1.0 + player.stage * 0.25
	if player.crouching:
		spread *= 0.6
	if player.aiming:
		spread *= 0.35
	else:
		spread *= 1.4     # от бедра стрелять заметно хуже

	# Для нового рига и его игровой стрельбы используется одна ориентация.
	var fire_basis: Basis = cam.global_transform.basis.orthonormalized()
	if use_fps_rig:
		fire_basis = fps_rig.call("get_fire_basis")
	var dir: Vector3 = fire_basis * Vector3(
		randf_range(-spread, spread), randf_range(-spread, spread), -1.0)
	_apply_hit(_cast(dir.normalized(), w["range"]), w["damage"], not w["loud"])

	# отдача
	var kick: float = w["recoil"] * (1.0 + maxf(player.stage - 3, 0.0) * 0.3)
	# У нового автомата отдача принадлежит FPSRig. Не поворачиваем
	# повторно Head и тело: иначе два независимых направления расходятся.
	if not use_fps_rig:
		head.rotation.x += kick
		if player.has_method("_clamp_look_pitch"):
			player.call("_clamp_look_pitch")
		else:
			head.rotation.x = clampf(head.rotation.x, deg_to_rad(-85), deg_to_rad(85))
		recoil_accum += kick * 0.6
		player.rotate_y(randf_range(-kick, kick) * 0.4)
	get_tree().call_group("arms", "on_fire", kick)

	# шум выстрела
	if w["loud"]:
		get_tree().call_group("mission", "on_alert")
	get_tree().call_group("enemies", "hear_shot", player.global_position, w["loud_radius"])

	_update_hud()
	if a["mag"] == 0 and a["spares"].size() > 0:
		_start_reload()


func _cast(dir: Vector3, dist: float) -> Dictionary:
	var from := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * dist)
	q.exclude = [player.get_rid()]
	q.collision_mask = 1
	return player.get_world_3d().direct_space_state.intersect_ray(q)


func _apply_hit(hit: Dictionary, dmg: float, silent: bool) -> void:
	if hit.is_empty():
		return
	var c: Object = hit["collider"]
	if c and c.has_method("take_damage"):
		c.take_damage(dmg, silent)


func _start_reload() -> void:
	var w: Dictionary = GUNS[current]
	if w["melee"] or reloading:
		return
	var a: Dictionary = ammo[current]
	if a["spares"].is_empty() or a["mag"] >= w["mag"]:
		return
	reloading = true
	get_tree().call_group("arms", "on_reload", w["reload"])
	reload_left = w["reload"]
	_update_hud()


func _finish_reload() -> void:
	reloading = false
	var a: Dictionary = ammo[current]
	# берём самую полную обойму, а старую (если в ней что-то осталось) кладём в запас
	var best := 0
	for i in a["spares"].size():
		if a["spares"][i] > a["spares"][best]:
			best = i
	var old: int = a["mag"]
	a["mag"] = a["spares"][best]
	a["spares"].remove_at(best)
	if old > 0:
		a["spares"].append(old)
	_update_hud()


func _update_hud() -> void:
	var w: Dictionary = GUNS[current]
	var a: Dictionary = ammo[current]
	get_tree().call_group("hud", "set_weapon", current, w["name"],
			int(a["mag"]), a["spares"].size(), w["melee"], reloading)

func _update_aim() -> void:
	var w: Dictionary = GUNS[current]
	var requested: bool = (InputMap.has_action(&"aim") and Input.is_action_pressed(&"aim")) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
	player.aiming = requested and not w["melee"] \
		and not reloading and not player.dead and player.carried == null \
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

	if player.aiming and current == "rifle" and is_instance_valid(fps_rig) and fps_rig.has_method("can_aim"):
		player.aiming = bool(fps_rig.call("can_aim"))
