extends Node

@export_group("Bolt")
# Matches the local offset in the previously supplied equip animation.
@export var bolt_offset := Vector3(0.0, 0.0, -0.75)
@export var bolt_duration: float = 0.09

@export_group("Shells")
@export var shell_direction := Vector3(1.0, 0.8, 0.15)
@export var shell_speed: float = 2.0
@export var shell_gravity: float = 9.8
@export var shell_lifetime: float = 1.5
@export var shell_spin: float = 15.0
@export var shell_pool_size: int = 16
@export var shell_mesh: Mesh
@export var shell_material: Material

@onready var bolt: Node3D = get_node_or_null("../../Bolt") as Node3D
@onready var shell_origin: Marker3D = get_node_or_null("../../ShellOrigin") as Marker3D

var bolt_base_position := Vector3.ZERO
var last_written_position := Vector3.ZERO
var bolt_timer: float = 0.0
var bolt_active: bool = false
var weapon_animation: Node
var shells: Array[MeshInstance3D] = []
var shell_velocities: Array[Vector3] = []
var shell_lives: Array[float] = []
var shell_axes: Array[Vector3] = []
var shell_index: int = 0

func _ready() -> void:
	process_priority = 100
	if bolt != null:
		bolt_base_position = bolt.position
		last_written_position = bolt.position
	else:
		push_warning("ShotDetails: Bolt not found")
	if shell_origin == null:
		push_warning("ShotDetails: ShellOrigin not found")
	create_shell_pool()

func play_shot(animation: Node = null) -> void:
	weapon_animation = animation
	if bolt != null:
		if not bolt_active or not bolt.position.is_equal_approx(last_written_position):
			bolt_base_position = bolt.position
		bolt_timer = 0.0
		bolt_active = true
		write_bolt(1.0)
	eject_shell()

func _process(delta: float) -> void:
	update_bolt(delta)
	update_shells(delta)

func write_bolt(weight: float) -> void:
	last_written_position = bolt_base_position + bolt_offset * weight
	bolt.position = last_written_position

func update_bolt(delta: float) -> void:
	if bolt == null or not bolt_active:
		return
	# Respect authored animation tracks if they have changed the base position.
	var animation_wrote := not bolt.position.is_equal_approx(last_written_position)
	if animation_wrote:
		bolt_base_position = bolt.position
	if is_instance_valid(weapon_animation) and weapon_animation.get("active_action") != &"":
		if not animation_wrote:
			write_bolt(0.0)
		bolt_active = false
		return
	var progress := clampf(bolt_timer / maxf(bolt_duration, 0.001), 0.0, 1.0)
	var weight := 1.0 - smoothstep(0.15, 1.0, progress)
	write_bolt(weight)
	if progress >= 1.0:
		bolt_active = false
	bolt_timer += delta

func create_shell_pool() -> void:
	var mesh_to_use: Mesh = shell_mesh
	if mesh_to_use == null:
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.004
		cylinder.bottom_radius = 0.004
		cylinder.height = 0.035
		cylinder.radial_segments = 8
		mesh_to_use = cylinder
	var material_to_use := shell_material
	if material_to_use == null:
		var brass := StandardMaterial3D.new()
		brass.albedo_color = Color("#A88C52")
		brass.metallic = 0.48
		brass.roughness = 0.44
		material_to_use = brass
	for i in range(maxi(shell_pool_size, 1)):
		var shell := MeshInstance3D.new()
		shell.mesh = mesh_to_use
		shell.material_override = material_to_use
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(shell)
		shell.top_level = true
		shell.hide()
		shells.append(shell)
		shell_velocities.append(Vector3.ZERO)
		shell_lives.append(0.0)
		shell_axes.append(Vector3.UP)

func eject_shell() -> void:
	if shell_origin == null or shells.is_empty():
		return
	var index := shell_index
	shell_index = (shell_index + 1) % shells.size()
	var shell := shells[index]
	shell.global_transform = shell_origin.global_transform.orthonormalized()
	var direction := shell_direction + Vector3(randf_range(-0.15, 0.15), randf_range(-0.15, 0.15), randf_range(-0.15, 0.15))
	shell_velocities[index] = shell_origin.global_basis.orthonormalized() * direction.normalized() * shell_speed
	var axis := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
	shell_axes[index] = axis.normalized() if axis.length_squared() > 0.001 else Vector3.UP
	shell_lives[index] = shell_lifetime
	shell.show()

func update_shells(delta: float) -> void:
	for i in range(shells.size()):
		if shell_lives[i] <= 0.0:
			continue
		shell_lives[i] -= delta
		if shell_lives[i] <= 0.0:
			shells[i].hide()
			continue
		shell_velocities[i].y -= shell_gravity * delta
		shells[i].global_position += shell_velocities[i] * delta
		shells[i].global_rotate(shell_axes[i], shell_spin * delta)
