@tool
extends MeshInstance3D

@export var size := 120.0
@export var cells := 120
@export var height := 0.6              # максимальный перепад, м
@export var noise_scale := 0.012
@export var flat_zones: Array[Node3D]  # сюда плиты, пути и здания: под ними земля выравнивается
@export var flat_radius := 12.0
@export var rebuild_now := false:
	set(v):
		build()
@export var flat_inner := 8.0       # внутри этого радиуса земля уходит под плиту
@export var under_depth := -0.3     # на сколько ниже плиты прячется земля
var noise: FastNoiseLite

func _ready() -> void:
	build()

func height_at(wx: float, wz: float) -> float:
	if noise == null:
		_setup_noise()
	var h := noise.get_noise_2d(wx, wz) * height
	h += noise.get_noise_2d(wx * 6.0, wz * 6.0) * height * 0.08
	for n in flat_zones:
		if n:
			var p := n.global_position - global_position
			var d := Vector2(wx, wz).distance_to(Vector2(p.x, p.z))
			h = lerpf(under_depth, h, smoothstep(flat_inner, flat_radius, d))
	return h - 0.1

func _setup_noise() -> void:
	noise = FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = noise_scale
	noise.fractal_octaves = 3
	noise.seed = 11

func build() -> void:
	_setup_noise()      # заново, чтобы подхватить изменённый noise_scale

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := size / cells
	var half := size * 0.5

	var hs := PackedFloat32Array()
	hs.resize((cells + 1) * (cells + 1))
	for z in cells + 1:
		for x in cells + 1:
			var wx := x * step - half
			var wz := z * step - half
			hs[z * (cells + 1) + x] = height_at(wx, wz)

	for z in cells:
		for x in cells:
			var p00 := Vector3(x * step - half, hs[z * (cells + 1) + x], z * step - half)
			var p10 := Vector3((x + 1) * step - half, hs[z * (cells + 1) + x + 1], z * step - half)
			var p01 := Vector3(x * step - half, hs[(z + 1) * (cells + 1) + x], (z + 1) * step - half)
			var p11 := Vector3((x + 1) * step - half, hs[(z + 1) * (cells + 1) + x + 1], (z + 1) * step - half)
			for tri in [[p00, p10, p01], [p10, p11, p01]]:
				for v in tri:
					st.set_uv(Vector2(v.x, v.z) * 0.25)
					st.add_vertex(v)
	st.generate_normals()
	mesh = st.commit()

	if is_inside_tree() and not Engine.is_editor_hint():
		for c in get_children():
			c.queue_free()
		create_trimesh_collision()
