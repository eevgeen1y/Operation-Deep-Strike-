@tool
extends MultiMeshInstance3D

@export var path: Path3D:
	set(v):
		path = v
		rebuild()
@export var spacing := 0.7                       # шаг шпал, м
@export var size := Vector3(2.6, 0.12, 0.26)     # длина поперёк пути, высота, ширина вдоль пути
@export var base_height := 0.25                  # верх насыпи
@export var rebuild_now := false:
	set(v):
		rebuild()


func _ready() -> void:
	rebuild.call_deferred()


func rebuild() -> void:
	if path == null or path.curve == null or not is_inside_tree():
		return
	var curve: Curve3D = path.curve
	var count: int = int(curve.get_baked_length() / spacing)

	var box := BoxMesh.new()
	box.size = size

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = box
	mm.instance_count = count

	for i in count:
		var t: Transform3D = curve.sample_baked_with_rotation(i * spacing + spacing * 0.5, true, false)
		t.origin.y += base_height + size.y * 0.5
		mm.set_instance_transform(i, t)
	multimesh = mm
