extends Node3D

@onready var bolt: Node3D = $ak47/Bolt
@onready var magazine: Node3D = $ak47/Magazine
@export var bolt_travel := 0.055            # ход затвора, м
@export var bolt_dir := Vector3(0, 0, 1)    # назад = +Z
@export var mag_drop := 0.30
@export var mag_dir := Vector3(0, -1, 0.35) # магазин выходит вниз и чуть назад
@export var flash_color := Color(1.0, 0.7, 0.35)
@export var flash_size := 0.22
@export var flash_light_energy := 1.2
@export var flash_light_range := 3.0
@export_range(0.0, 1.0, 0.05) var flash_light_specular := 0.05

var busy := false
var muzzle: Node3D
var grip_mag: Node3D
var grip_bolt: Node3D
var bolt_base := Vector3.ZERO
var mag_base := Vector3.ZERO
var fire_t := 1.0
var flash_t := 1.0
var reload_u := -1.0
var reload_len := 2.0
var flash_mesh: MeshInstance3D
var flash_quad: QuadMesh
var flash_mat: ShaderMaterial
var flash_light: OmniLight3D


func _ready() -> void:
	muzzle = get_node_or_null("Muzzle")
	grip_mag = get_node_or_null("MagGrip")
	grip_bolt = get_node_or_null("BoltGrip")
	if bolt:
		bolt_base = bolt.position
	if magazine:
		mag_base = magazine.position
	_build_flash()


func _build_flash() -> void:
	var parent: Node3D = muzzle if muzzle else self

	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform vec4 col : source_color;
uniform float intensity = 1.0;
uniform float rot = 0.0;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float c = cos(rot);
	float s = sin(rot);
	p = vec2(c * p.x - s * p.y, s * p.x + c * p.y);
	float r = length(p);
	float a = atan(p.y, p.x);
	float core = exp(-r * r * 7.0);
	float star = pow(abs(cos(a * 2.5)), 24.0) * exp(-r * 2.2);
	float rays = pow(abs(cos(a * 5.0 + 1.0)), 30.0) * exp(-r * 3.5) * 0.6;
	float v = (core * 1.3 + star + rays) * (1.0 - smoothstep(0.75, 1.0, r));
	float opacity = clamp(v * intensity, 0.0, 1.0);
	if (opacity < 0.002) {
		discard;
	}
	ALBEDO = mix(col.rgb, vec3(1.0), clamp(core * intensity, 0.0, 1.0));
	ALPHA = opacity;
}
"""
	flash_mat = ShaderMaterial.new()
	flash_mat.shader = sh
	flash_mat.set_shader_parameter("col", flash_color)

	flash_quad = QuadMesh.new()
	flash_quad.size = Vector2(flash_size, flash_size)
	flash_mesh = MeshInstance3D.new()
	flash_mesh.mesh = flash_quad
	flash_mesh.material_override = flash_mat
	flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash_mesh.visible = false
	parent.add_child(flash_mesh)

	flash_light = OmniLight3D.new()
	flash_light.omni_range = flash_light_range
	flash_light.light_specular = flash_light_specular
	flash_light.light_color = flash_color
	flash_light.shadow_enabled = false
	flash_light.light_energy = 0.0
	flash_light.visible = false
	parent.add_child(flash_light)


# ---------- вызовы из arms.gd ----------

func on_fire() -> void:
	fire_t = 0.0
	flash_t = 0.0
	var s := randf_range(0.8, 1.3)
	flash_quad.size = Vector2(flash_size, flash_size) * s
	flash_mat.set_shader_parameter("rot", randf() * TAU)
	flash_mat.set_shader_parameter("intensity", 1.0)
	flash_light.light_energy = flash_light_energy
	flash_mesh.visible = true
	flash_light.visible = true


func on_reload(length: float) -> void:
	reload_u = 0.0
	reload_len = maxf(length, 0.5)
	busy = true


# ---------- анимация ----------

# переводит смещение из пространства оружия в локальное пространство узла
func _local(n: Node3D, v: Vector3) -> Vector3:
	var p := n.get_parent() as Node3D
	if p == null:
		return v
	return (p.global_transform.basis.inverse() * global_transform.basis) * v


func _reload_state() -> Dictionary:
	# возвращает смещение магазина, видимость, рывок затвора и фазу
	var u := clampf(reload_u / reload_len, 0.0, 1.0)
	var mag_off := 0.0
	var mag_vis := true
	var pull := 0.0
	if u >= 0.12 and u < 0.32:
		var t := (u - 0.12) / 0.2
		mag_off = t * t * mag_drop
	elif u >= 0.32 and u < 0.40:
		mag_vis = false
		mag_off = mag_drop
	elif u >= 0.40 and u < 0.58:
		var t2 := (u - 0.40) / 0.18
		mag_off = (1.0 - t2) * (1.0 - t2) * mag_drop
	if u >= 0.76 and u < 0.84:
		pull = (u - 0.76) / 0.08
	elif u >= 0.84 and u < 0.90:
		pull = 1.0 - (u - 0.84) / 0.06
	return {"u": u, "mag_off": mag_off, "mag_vis": mag_vis, "pull": pull}


func _process(delta: float) -> void:
	# вспышка и свет
	if flash_t < 1.0:
		flash_t += delta / 0.055
		var k := clampf(1.0 - flash_t, 0.0, 1.0)
		flash_mat.set_shader_parameter("intensity", k)
		flash_light.light_energy = flash_light_energy * k
		if flash_t >= 1.0:
			flash_mesh.visible = false
			flash_light.visible = false

	# ход затвора при выстреле
	var fire_k := 0.0
	if fire_t < 1.0:
		fire_t += delta / 0.075
		fire_k = sin(PI * clampf(fire_t, 0.0, 1.0))

	var mag_off := 0.0
	var pull := 0.0
	var mag_vis := true
	if reload_u >= 0.0:
		reload_u += delta
		var st := _reload_state()
		mag_off = st["mag_off"]
		mag_vis = st["mag_vis"]
		pull = st["pull"]
		if reload_u >= reload_len:
			reload_u = -1.0
			busy = false
			mag_off = 0.0
			mag_vis = true
			pull = 0.0

	if bolt:
		var back := (fire_k + pull * 1.6) * bolt_travel
		bolt.position = bolt_base + _local(bolt, bolt_dir.normalized() * back)
	if magazine:
		magazine.visible = mag_vis
		magazine.position = mag_base + _local(magazine, mag_dir.normalized() * mag_off)


# положение левой руки в пространстве оружия (base = обычное положение на цевье)
func left_hand_pos(base: Vector3) -> Vector3:
	if reload_u < 0.0 or grip_mag == null or grip_bolt == null:
		return base
	var st := _reload_state()
	var u: float = st["u"]
	var mp := grip_mag.position
	var bp := grip_bolt.position
	if u < 0.10:
		return base.lerp(mp, smoothstep(0.0, 1.0, u / 0.10))
	elif u < 0.58:
		return mp + mag_dir.normalized() * float(st["mag_off"])
	elif u < 0.66:
		return mp.lerp(bp, smoothstep(0.0, 1.0, (u - 0.58) / 0.08))
	elif u < 0.90:
		return bp + bolt_dir.normalized() * (bolt_travel * 1.6 * float(st["pull"]))
	return bp.lerp(base, smoothstep(0.0, 1.0, (u - 0.90) / 0.10))
