extends Node3D

@export var max_length := 14.0
@export var strength := 0.10      # яркость луча
@export var color := Color(1.0, 0.92, 0.78)

var mesh_inst: MeshInstance3D
var cone: CylinderMesh
var mat: ShaderMaterial
var player: Node


func _ready() -> void:
	player = get_tree().get_first_node_in_group("player")

	cone = CylinderMesh.new()
	cone.height = 1.0
	cone.bottom_radius = 0.0          # острие у фонарика
	cone.radial_segments = 24
	cone.rings = 1

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform vec4 beam_color : source_color;
uniform float strength = 0.5;
uniform float len = 1.0;
varying float t;

void vertex() {
	t = VERTEX.y / len + 0.5;
}

void fragment() {
	float fade = smoothstep(0.0, 0.12, t) * (1.0 - t);
	float shimmer = 0.85 + 0.15 * sin(TIME * 3.0 + t * 20.0);
	ALBEDO = beam_color.rgb * strength * edge * fade * shimmer;
}
"""
	mat = ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("beam_color", color)
	mat.set_shader_parameter("strength", strength)

	mesh_inst = MeshInstance3D.new()
	mesh_inst.mesh = cone
	mesh_inst.material_override = mat
	mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_inst.rotation_degrees.x = -90.0   # ось конуса вдоль -Z
	add_child(mesh_inst)


func _physics_process(_delta: float) -> void:
	var light := get_parent() as SpotLight3D
	var from := global_position
	var dir := -global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * max_length)
	q.collision_mask = 1
	if player:
		q.exclude = [player.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var length: float = max_length
	if not hit.is_empty():
		length = maxf(from.distance_to(hit["position"]) - 0.05, 0.3)

	var half_angle: float = deg_to_rad(light.spot_angle) if light else 0.25
	var radius: float = tan(half_angle) * length
	cone.height = length
	mat.set_shader_parameter("len", length)
	cone.top_radius = radius
	mesh_inst.position = Vector3(0, 0, -length * 0.5)
