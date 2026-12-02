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
const SCENES := {
	"knife": "res://weapons/knife.tscn",
	"pistol": "res://weapons/pistol.tscn",
	"pistol_s": "res://weapons/pistol_s.tscn",
	"rifle": "res://weapons/rifle.tscn",
}

const FRONT := {"knife": 0.25, "pistol": 0.28, "pistol_s": 0.42, "rifle": 0.70}

var mount: Node3D
var fx: Node3D
var base_l := Vector3.ZERO

var hand_off := Vector3.ZERO
var hand_vel := Vector3.ZERO
var hand_rot := Vector3.ZERO
var hand_rvel := Vector3.ZERO
var last_step := 0
var was_air := false

@export var aim_follow := 0.55   # 0 = руки не следуют за камерой, 1 = жёстко привязаны
@export var sway_amount := 0.15
@export var snap_kick := 4.0
@export var snap_stiff := 240.0
@export var snap_damp := 14.0
var snap_off := Vector2.ZERO
var snap_vel := Vector2.ZERO
@export var sway_return := 10.0
@export var sway_limit := 0.12       # радианы, раньше было 0.12
@export var sway_shift := 0.08       # насколько оружие смещается, а не только поворачивается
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
	if SCENES.has(id) and ResourceLoader.exists(SCENES[id]):
		return (load(SCENES[id]) as PackedScene).instantiate()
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
	_disable_shadows(weapon)
	fx = weapon if weapon.has_method("on_fire") else null

	mount = weapon.get_node_or_null("LightMount")
	var gr := weapon.get_node_or_null("GripR") as Node3D
	var gl := weapon.get_node_or_null("GripL") as Node3D
	var p: Dictionary = POSES[id]
	var rpos: Vector3 = gr.position if gr else GRIP
	(r_hand.mesh as BoxMesh).size = Vector3(0.06, 0.08, 0.09)
	r_hand.position = rpos
	r_hand.rotation = Vector3.ZERO
	_limb(r_arm, rpos + Vector3(0, -0.01, 0.04), R_SHOULDER, 0.08)

	var has_left: bool = gl != null or p.has("left")
	l_hand.visible = has_left
	l_arm.visible = has_left
	if has_left:
		var lp: Vector3 = gl.position if gl else p["left"]
		(l_hand.mesh as BoxMesh).size = Vector3(0.06, 0.07, 0.09)
		l_hand.position = lp
		base_l = lp
		l_hand.rotation = Vector3.ZERO
		_limb(l_arm, lp + Vector3(0, -0.01, 0.04), L_SHOULDER, 0.08)

# ---------- вызовы из weapons.gd ----------

func on_switch(id: String) -> void:
	if id == current and pending == "":
		return
	reload_t = -1.0
	pending = id


func on_fire(kick: float) -> void:
	if fx:
		fx.on_fire()
	kick_pos = minf(kick_pos + kick * 4.0, 0.12)
	kick_rot = minf(kick_rot + rad_to_deg(kick) * 2.0, 12.0)
	hand_vel += Vector3(randf_range(-0.05, 0.05), 0.08, 0.35 * kick * 10.0)
	hand_rvel += Vector3(kick * 900.0, randf_range(-25.0, 25.0), randf_range(-25.0, 25.0))

func on_reload(length: float) -> void:
	if fx:
		fx.on_reload(length)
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
	var turn := Vector2(pitch_d, yaw_d) / maxf(delta, 0.001)
	var kick := turn.limit_length(10.0) * snap_kick * delta
	snap_vel += kick * 60.0 * (1.0 - 0.6 * (1.0 if player.aiming else 0.0))
	snap_vel += (-snap_off * snap_stiff - snap_vel * snap_damp) * delta
	snap_off += snap_vel * delta
	snap_off = snap_off.limit_length(7.0)
	prev_yaw = player.rotation.y
	prev_pitch = head.rotation.x
	sway.y = clampf(sway.y - yaw_d * sway_amount, -sway_limit, sway_limit)
	sway.x = clampf(sway.x - pitch_d * sway_amount, -sway_limit, sway_limit)
	var sr := sway_return * (3.0 if player.aiming else 1.0)
	sway = sway.lerp(Vector2.ZERO, 1.0 - exp(-sr * delta))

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

	# стена близко: оружие отодвигается назад по фактической длине
	var origin := cam.global_position
	var cb := cam.global_transform.basis
	var nearest := 99.0
	for off in [-0.18, 0.0, 0.18]:
		var dir: Vector3 = (-cb.z + cb.x * off).normalized()
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 1.6)
		q.collision_mask = 1
		q.exclude = [player.get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			nearest = minf(nearest, origin.distance_to(hit["position"]))
	var pose_z: float = POSES[current]["pos"].z
	var front: float = -pose_z + FRONT.get(current, 0.5) + 0.06
	var pen_target := clampf(front - nearest, 0.0, 0.7) if nearest < 90.0 else 0.0
	var pen_rate := 22.0 if pen_target > wall_amt else 8.0
	wall_amt = lerpf(wall_amt, pen_target, 1.0 - exp(-pen_rate * delta))

	# базовая поза
	var pose: Dictionary = POSES[current]
	var pos: Vector3 = pose["pos"]
	var rot: Vector3 = pose["rot"]
	var aim_target := 1.0 if (player.aiming and pending == "" and pose.has("ads")) else 0.0
	aim_amt = move_toward(aim_amt, aim_target, delta / 0.14)
	var a := smoothstep(0.0, 1.0, aim_amt)
	if a > 0.0 and pose.has("ads"):
		pos = pos.lerp(pose["ads"], a)
		rot = rot.lerp(Vector3.ZERO, a)
	var calm := 1.0 - 0.75 * a
	cam.fov = lerpf(base_fov, base_fov * 0.82, a)

	if carrying:
		pos = Vector3(0.0, -0.30, -0.35)
		rot = Vector3(-10, 0, 0)

	pos += Vector3(0.04, -0.10, 0.04) * sprint_amt
	rot += Vector3(-28, 22, 6) * sprint_amt
	pos += Vector3(0.0, -wall_amt * 0.25, wall_amt)
	rot += Vector3(wall_amt * 80.0, 0.0, 0.0)
	pos.y -= 0.25 * lowered
	rot.x -= 35.0 * lowered

	# перезарядка: оружие уходит вниз и в сторону
	if reload_t >= 0.0:
		reload_t += delta
		var ra := sin(PI * clampf(reload_t / reload_len, 0.0, 1.0)) * (0.35 if fx else 1.0)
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

	# покачивание при ходьбе: в прицеле быстро затухает при остановке
	var spd := Vector2(player.velocity.x, player.velocity.z).length()
	var k_target := clampf(spd / player.walk_speed, 0.0, 1.7) if player.is_on_floor() else 0.0
	var settle_rate := 14.0 if player.aiming else 6.0
	walk_k = lerpf(walk_k, k_target, 1.0 - exp(-settle_rate * delta))
	var bt: float = player.bob_time
	var walk_calm := 1.0 - 0.5 * a
	pos += Vector3(cos(bt * 0.5) * 0.012, (sin(bt * 2.0 - PI * 0.5) * 0.5 - 0.5) * 0.014, 0.0) * walk_k * walk_calm

	# дрожь рук при тяжёлом ранении
	if player.stage >= 4:
		pos += Vector3(sin(t * 17.0), cos(t * 13.0), 0.0) * 0.003 * (player.stage - 3)

	# отставание при повороте
	pos.x -= sway.y * sway_shift * calm
	pos.y += sway.x * sway_shift * calm
	rot += Vector3(rad_to_deg(sway.x), rad_to_deg(sway.y), -rad_to_deg(sway.y) * 0.4) * calm

	# стоим и целимся: прижимаем позу к идеальной точке ADS (максимальная точность)
	if player.aiming and pose.has("ads") and spd < 0.3 and a > 0.95 \
			and reload_t < 0.0 and swing_t < 0.0 and not carrying:
		pos = pose["ads"] + Vector3(0.0, 0.0, kick_pos)
		rot = Vector3(kick_rot, 0.0, 0.0)

	# --- живая тряска ---
	var shake_k := 1.0 - 0.65 * a            # в прицеле слабее, но не ноль
	var step_idx := int(floor(player.bob_time / PI))
	if step_idx != last_step:
		last_step = step_idx
		if walk_k > 0.2:
			var side := 1.0 if step_idx % 2 == 0 else -1.0
			hand_vel += Vector3(0.10 * side, -0.35, 0.12) * walk_k * shake_k
			hand_rvel += Vector3(18.0, 10.0 * side, 14.0 * side) * walk_k * shake_k
	var in_air: bool = not player.is_on_floor()
	if was_air and not in_air:
		hand_vel += Vector3(0.0, -0.9, 0.2)
		hand_rvel += Vector3(40.0, 0.0, 0.0)
	was_air = in_air

	# пружина
	hand_vel += (-hand_off * 170.0 - hand_vel * 13.0) * delta
	hand_off += hand_vel * delta
	hand_rvel += (-hand_rot * 170.0 - hand_rvel * 13.0) * delta
	hand_rot += hand_rvel * delta

	# непрерывный «дрейф» рук: несколько несовпадающих частот
	var wob := 0.25 + walk_k * 0.9 + sprint_amt * 0.8
	var drift := Vector3(
		sin(t * 1.3) + sin(t * 2.9 + 1.0) * 0.5,
		sin(t * 1.7 + 2.0) + sin(t * 3.7) * 0.5,
		sin(t * 2.3 + 4.0) * 0.5) * 0.0035 * wob * shake_k
	var drift_r := Vector3(
		sin(t * 1.9 + 1.0), sin(t * 1.1 + 3.0), sin(t * 2.7)) * 0.9 * wob * shake_k

	# взгляд вниз: руки подтягиваются к груди и не уходят в тело
	var down: float = clampf(-head.rotation.x / deg_to_rad(70.0), 0.0, 1.0)   # 0 = прямо, 1 = вниз
	pos += Vector3(0.0, 0.0, 0.0)
	pos.y += 0.22 * down
	pos.z += 0.10 * down
	rot.x += 20.0 * down

	pos.y = maxf(pos.y, -0.38 + 0.15 * down)

	var f := 1.0 - exp(-pos_smooth * delta)
	cur_pos = cur_pos.lerp(pos, f)
	cur_rot = cur_rot.lerp(rot, f)
	# в прицеле руки привязаны к реальной камере, чтобы целик всегда был на линии взгляда
	# в прицеле руки частично следуют за камерой: целик не убегает, но качка рук остаётся
	var cam_shift: Vector3 = cam.position - player.cam_offset
	var anchor: Vector3 = player.cam_offset + cam_shift * aim_follow * a
	# левая рука следует за анимацией перезарядки
	if fx and l_hand.visible:
		var lp2: Vector3 = fx.left_hand_pos(base_l)
		if not lp2.is_equal_approx(l_hand.position):
			l_hand.position = lp2
			_limb(l_arm, lp2 + Vector3(0, -0.01, 0.04), L_SHOULDER, 0.08)
	rig.position = cur_pos + anchor + hand_off + drift
	rig.rotation_degrees = cur_rot + cam.rotation_degrees * aim_follow * a + hand_rot + drift_r
	rig.rotation_degrees += Vector3(snap_off.x, snap_off.y, -snap_off.y * 0.3)
	
	var fl := head.get_node("Flashlight") as Node3D
	var sp := head.get_node("FlashlightSpill") as Node3D
	if mount and is_instance_valid(mount) and not carrying:
		var target: Transform3D = mount.global_transform
		var qf := PhysicsRayQueryParameters3D.create(cam.global_position, target.origin)
		qf.collision_mask = 1
		qf.exclude = [player.get_rid()]
		var hf := get_world_3d().direct_space_state.intersect_ray(qf)
		if not hf.is_empty():
			target.origin = hf["position"] + hf["normal"] * 0.25
		fl.global_transform = target
	else:
		fl.transform = Transform3D(Basis.IDENTITY, player.cam_offset + Vector3(0.0, 0.05, 0.0))
	sp.global_transform = fl.global_transform

func _disable_shadows(node: Node) -> void:
	if node is GeometryInstance3D:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	for child in node.get_children():
		_disable_shadows(child)
