extends Node3D

# Позиция и поворот (градусы) оружия относительно Head, и положение левой руки
const POSES := {
	"knife":    {"pos": Vector3(0.20, -0.24, -0.40), "rot": Vector3(-15, 12, 8)},
	"pistol":   {"pos": Vector3(0.14, -0.17, -0.36), "rot": Vector3(0, 0, 0),
		"left": Vector3(-0.025, -0.045, 0.0), "ads": Vector3(0.0, -0.062, -0.30)},
	"pistol_s": {"pos": Vector3(0.14, -0.17, -0.36), "rot": Vector3(0, 0, 0),
		"left": Vector3(-0.025, -0.045, 0.0), "ads": Vector3(0.0, -0.062, -0.30)},
	"rifle":    {"pos": Vector3(0.17, -0.20, -0.40), "rot": Vector3(0, 0, 0),
		"left": Vector3(-0.02, -0.05, -0.30), "ads": Vector3(0.0, -0.066, -0.32)},
}
const R_SHOULDER := Vector3(0.26, -0.36, 0.60)
const L_SHOULDER := Vector3(-0.26, -0.36, 0.60)
const GRIP := Vector3(0.0, -0.04, 0.03)

@export var sway_amount := 1.2
@export var sway_return := 6.0
@export var sway_limit := 0.45        # радианы, раньше было 0.12
@export var sway_shift := 0.35        # насколько оружие смещается, а не только поворачивается
@export var pos_smooth := 18.0
@export var wall_distance := 0.9      # ближе этого оружие опускается

var player                              # без типа: берём свойства игрока напрямую
var head: Node3D
var rig: Node3D
var weapon: Node3D
var r_arm: MeshInstance3D
var l_arm: MeshInstance3D
var r_hand: MeshInstance3D
var l_hand: MeshInstance3D

var sleeve_mat := StandardMaterial3D.new()
var glove_mat := StandardMaterial3D.new()
var gun_mat := StandardMaterial3D.new()
var metal_mat := StandardMaterial3D.new()

var current := "knife"
var pending := ""
var lowered := 0.0
var sway := Vector2.ZERO
var prev_yaw := 0.0
var prev_pitch := 0.0
var kick_pos := 0.0
var kick_rot := 0.0
var reload_t := -1.0
var reload_len := 1.0
var swing_t := -1.0
var sprint_amt := 0.0
var wall_amt := 0.0
var cur_pos := Vector3.ZERO
var cur_rot := Vector3.ZERO

var cam: Camera3D
var base_fov := 75.0
var aim_amt := 0.0
var walk_k := 0.0

func _ready() -> void:
	add_to_group("arms")
	head = get_parent()
	player = head.get_parent()
	cam = head.get_node("Camera3D")
	base_fov = cam.fov

	sleeve_mat.albedo_color = Color(0.16, 0.20, 0.15)
	glove_mat.albedo_color = Color(0.07, 0.07, 0.08)
	gun_mat.albedo_color = Color(0.09, 0.09, 0.10)
	metal_mat.albedo_color = Color(0.30, 0.31, 0.33)
	for m in [sleeve_mat, glove_mat, gun_mat, metal_mat]:
		m.roughness = 1.0

	rig = Node3D.new()
	add_child(rig)
	r_arm = _make_box(sleeve_mat)
	l_arm = _make_box(sleeve_mat)
	r_hand = _make_box(glove_mat)
	l_hand = _make_box(glove_mat)

	prev_yaw = player.rotation.y
	prev_pitch = head.rotation.x
	_set_weapon(current)


# ---------- сборка модели ----------

func _make_box(mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = BoxMesh.new()
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(m)
	return m


func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material,
		rot_deg := Vector3.ZERO) -> void:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	m.mesh = b
	m.material_override = mat
	m.position = pos
	m.rotation_degrees = rot_deg
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)


func _limb(m: MeshInstance3D, from: Vector3, to: Vector3, thick: float) -> void:
	var d := to - from
	var box := m.mesh as BoxMesh
	box.size = Vector3(thick, thick, d.length())
	m.transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), (from + to) * 0.5)


func _build(id: String) -> Node3D:
	var w := Node3D.new()
	match id:
		"knife":
			_add_box(w, Vector3(0.03, 0.03, 0.11), Vector3(0, 0, 0.02), gun_mat)
			_add_box(w, Vector3(0.012, 0.04, 0.20), Vector3(0, 0.005, -0.13), metal_mat)
		"pistol", "pistol_s":
			_add_box(w, Vector3(0.035, 0.045, 0.18), Vector3(0, 0.02, -0.06), gun_mat)
			_add_box(w, Vector3(0.03, 0.09, 0.04), Vector3(0, -0.03, 0.02), gun_mat, Vector3(-12, 0, 0))
			_add_box(w, Vector3(0.014, 0.012, 0.012), Vector3(0, 0.05, 0.03), metal_mat)
			_add_box(w, Vector3(0.008, 0.012, 0.012), Vector3(0, 0.05, -0.14), metal_mat)
			if id == "pistol_s":
				var s := MeshInstance3D.new()
				var c := CylinderMesh.new()
				c.top_radius = 0.02
				c.bottom_radius = 0.02
				c.height = 0.14
				s.mesh = c
				s.material_override = metal_mat
				s.rotation_degrees = Vector3(90, 0, 0)
				s.position = Vector3(0, 0.02, -0.22)
				s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				w.add_child(s)
		"rifle":
			_add_box(w, Vector3(0.05, 0.07, 0.40), Vector3(0, 0.01, -0.08), gun_mat)
			_add_box(w, Vector3(0.025, 0.025, 0.22), Vector3(0, 0.02, -0.40), metal_mat)
			_add_box(w, Vector3(0.04, 0.04, 0.22), Vector3(0, -0.005, -0.26), gun_mat)
			_add_box(w, Vector3(0.03, 0.12, 0.05), Vector3(0, -0.08, -0.04), gun_mat, Vector3(10, 0, 0))
			_add_box(w, Vector3(0.04, 0.08, 0.16), Vector3(0, -0.005, 0.22), gun_mat)
			_add_box(w, Vector3(0.012, 0.028, 0.012), Vector3(0, 0.058, 0.02), metal_mat)
			_add_box(w, Vector3(0.008, 0.035, 0.008), Vector3(0, 0.05, -0.46), metal_mat)
	return w


func _set_weapon(id: String) -> void:
	current = id
	if weapon:
		weapon.queue_free()
	weapon = _build(id)
	rig.add_child(weapon)

	var p: Dictionary = POSES[id]
	(r_hand.mesh as BoxMesh).size = Vector3(0.06, 0.08, 0.09)
	r_hand.position = GRIP
	r_hand.rotation = Vector3.ZERO
	_limb(r_arm, GRIP + Vector3(0, -0.01, 0.04), R_SHOULDER, 0.08)

	var has_left: bool = p.has("left")
	l_hand.visible = has_left
	l_arm.visible = has_left
	if has_left:
		var lp: Vector3 = p["left"]
		(l_hand.mesh as BoxMesh).size = Vector3(0.06, 0.07, 0.09)
		l_hand.position = lp
		l_hand.rotation = Vector3.ZERO
		_limb(l_arm, lp + Vector3(0, -0.01, 0.04), L_SHOULDER, 0.08)


# ---------- вызовы из weapons.gd ----------

func on_switch(id: String) -> void:
	if id == current and pending == "":
		return
	reload_t = -1.0
	pending = id


func on_fire(kick: float) -> void:
	kick_pos = minf(kick_pos + kick * 4.0, 0.12)
	kick_rot = minf(kick_rot + rad_to_deg(kick) * 2.0, 12.0)


func on_reload(length: float) -> void:
	reload_t = 0.0
	reload_len = maxf(length, 0.1)


func on_melee() -> void:
	swing_t = 0.0


# ---------- анимация ----------

func _process(delta: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0

	# отставание от поворота: оружие чуть запаздывает за мышью
	var yaw_d: float = angle_difference(prev_yaw, player.rotation.y)
	var pitch_d: float = head.rotation.x - prev_pitch
	prev_yaw = player.rotation.y
	prev_pitch = head.rotation.x
	sway.y = clampf(sway.y - yaw_d * sway_amount, -sway_limit, sway_limit)
	sway.x = clampf(sway.x - pitch_d * sway_amount, -sway_limit, sway_limit)
	sway = sway.lerp(Vector2.ZERO, 1.0 - exp(-sway_return * delta))

	# смена оружия: опустить, поменять модель, поднять
	if pending != "":
		lowered = minf(lowered + delta / 0.12, 1.0)
		if lowered >= 1.0:
			_set_weapon(pending)
			pending = ""
	else:
		lowered = maxf(lowered - delta / 0.16, 0.0)

	var carrying: bool = player.carried != null
	weapon.visible = not carrying

	sprint_amt = move_toward(sprint_amt, 1.0 if player.sprinting else 0.0, delta * 5.0)

	# стена близко: оружие опускается и поднимает ствол
	var origin := head.global_position
	var dir := -head.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * wall_distance)
	q.collision_mask = 1
	q.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var wall_target := 0.0
	if not hit.is_empty() and not player.aiming:
		var dist: float = origin.distance_to(hit["position"])
		wall_target = clampf((wall_distance - dist) / 0.6, 0.0, 1.0)
	wall_amt = lerpf(wall_amt, wall_target, 1.0 - exp(-6.0 * delta))

	# базовая поза
	var pose: Dictionary = POSES[current]
	var pos: Vector3 = pose["pos"]
	var rot: Vector3 = pose["rot"]
	var aim_target := 1.0 if (player.aiming and pending == "" and pose.has("ads")) else 0.0
	aim_amt = move_toward(aim_amt, aim_target, delta / 0.14)
	var a := smoothstep(0.0, 1.0, aim_amt)
	if a > 0.0:
		pos = pos.lerp(pose["ads"], a)
		rot = rot.lerp(Vector3.ZERO, a)
	var calm := 1.0 - 0.75 * a
	cam.fov = lerpf(base_fov, base_fov * 0.82, a)

	if carrying:
		pos = Vector3(0.0, -0.30, -0.35)
		rot = Vector3(-10, 0, 0)

	pos += Vector3(0.04, -0.10, 0.04) * sprint_amt
	rot += Vector3(-28, 22, 6) * sprint_amt
	pos += Vector3(0.0, -0.08, 0.12) * wall_amt * (1.0 - a)
	rot += Vector3(35, 0, 0) * wall_amt * (1.0 - a)
	pos.y -= 0.25 * lowered
	rot.x -= 35.0 * lowered

	# перезарядка: оружие уходит вниз и в сторону
	if reload_t >= 0.0:
		reload_t += delta
		var ra := sin(PI * clampf(reload_t / reload_len, 0.0, 1.0))
		pos += Vector3(-0.06, -0.16, 0.06) * ra
		rot += Vector3(-30, -10, 35) * ra
		if reload_t >= reload_len:
			reload_t = -1.0

	# удар ножом
	if swing_t >= 0.0:
		swing_t += delta / 0.28
		var s := sin(PI * clampf(swing_t, 0.0, 1.0))
		pos += Vector3(-0.22, 0.02, -0.12) * s
		rot += Vector3(10, -40, -50) * s
		if swing_t >= 1.0:
			swing_t = -1.0

	# отдача
	kick_pos = lerpf(kick_pos, 0.0, 1.0 - exp(-14.0 * delta))
	kick_rot = lerpf(kick_rot, 0.0, 1.0 - exp(-14.0 * delta))
	pos.z += kick_pos
	rot.x += kick_rot

	# покачивание при ходьбе (не совпадает по фазе с камерой) и дыхание
	var spd := Vector2(player.velocity.x, player.velocity.z).length()
	var k_target := clampf(spd / player.walk_speed, 0.0, 1.7) if player.is_on_floor() else 0.0
	walk_k = lerpf(walk_k, k_target, 1.0 - exp(-6.0 * delta))
	var bt: float = player.bob_time
	var walk_calm := 1.0 - 0.9 * a        # при прицеливании почти полностью гасим
	pos += Vector3(cos(bt * 0.5) * 0.012, (sin(bt * 2.0 - PI * 0.5) * 0.5 - 0.5) * 0.014, 0.0) * walk_k * walk_calm

	# дрожь рук при тяжёлом ранении
	if player.stage >= 4:
		pos += Vector3(sin(t * 17.0), cos(t * 13.0), 0.0) * 0.003 * (player.stage - 3)

	# отставание при повороте
	pos.x -= sway.y * sway_shift * calm
	pos.y += sway.x * sway_shift * calm
	rot += Vector3(rad_to_deg(sway.x), rad_to_deg(sway.y), -rad_to_deg(sway.y) * 0.4) * calm

	var f := 1.0 - exp(-pos_smooth * delta)
	cur_pos = cur_pos.lerp(pos, f)
	cur_rot = cur_rot.lerp(rot, f)
	rig.position = cur_pos
	rig.rotation_degrees = cur_rot
