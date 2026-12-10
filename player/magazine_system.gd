extends Node

signal changed

@export_group("Ammunition")
@export var magazine_capacity: int = 30
@export var spare_magazine_count: int = 3

@export_group("Magazine Visuals")
@export var weapon_magazine: Node3D
@export var weapon_cartridge: Node3D
@export var hand_cartridge: Node3D
@export var hand_magazine: Node3D

@export_group("Cartridge Material")
@export var auto_material: bool = true
@export var weapon_tip_at_max: bool = true
@export var hand_tip_at_max: bool = true

var magazine_rounds: int = 0
var chambered: bool = false
var spare_magazines: Array[int] = []

var reload_active: bool = false
var reload_inserted: bool = false
var reload_new_in_hand: bool = false
var reload_index: int = -1
var reload_old_rounds: int = 0
var reload_new_rounds: int = 0

# Procedural material: no UV texture is required.
const CARTRIDGE_SHADER = """
shader_type spatial;
uniform vec3 long_axis = vec3(0.0, 1.0, 0.0);
uniform float axis_min = 0.0;
uniform float axis_size = 1.0;
uniform bool tip_at_max = true;
uniform vec4 brass : source_color = vec4(0.66, 0.51, 0.26, 1.0);
uniform vec4 copper : source_color = vec4(0.62, 0.32, 0.16, 1.0);
varying vec3 mesh_pos;
void vertex() {
    mesh_pos = VERTEX;
}
void fragment() {
    float t = clamp((dot(mesh_pos, long_axis) - axis_min) / max(axis_size, 0.0001), 0.0, 1.0);
    if (!tip_at_max) { t = 1.0 - t; }
    float tip = smoothstep(0.66, 0.69, t);
    vec3 cell = floor(mesh_pos / max(axis_size, 0.0001) * 220.0);
    float grain = fract(sin(dot(cell, vec3(12.9898, 78.233, 39.346))) * 43758.5453);
    ALBEDO = mix(brass.rgb, copper.rgb, tip) * mix(0.88, 1.04, grain);
    METALLIC = 0.48;
    ROUGHNESS = mix(0.44, 0.54, grain);
    SPECULAR = 0.35;
}
"""

func _ready() -> void:
	process_priority = 150
	var capacity := maxi(magazine_capacity, 1)
	magazine_rounds = capacity - 1
	chambered = true
	spare_magazines.clear()
	for i in range(maxi(spare_magazine_count, 0)):
		spare_magazines.append(capacity)
	call_deferred("setup_visuals")

func _process(_delta: float) -> void:
	# Run after the AnimationTree writes its visibility tracks.
	update_cartridges()

func can_fire() -> bool:
	return chambered and not reload_active

func try_fire() -> bool:
	if not can_fire():
		return false
	chambered = false
	feed_chamber()
	notify_changed()
	return true

func feed_chamber() -> void:
	if not chambered and magazine_rounds > 0:
		magazine_rounds -= 1
		chambered = true

func get_best_magazine_index() -> int:
	var best_index: int = -1
	var best_amount: int = 0
	for i in range(spare_magazines.size()):
		if spare_magazines[i] > best_amount:
			best_amount = spare_magazines[i]
			best_index = i
	return best_index

func can_reload() -> bool:
	if reload_active:
		return false
	var index := get_best_magazine_index()
	return index >= 0 and spare_magazines[index] > magazine_rounds

func begin_reload() -> bool:
	if not can_reload():
		return false
	reload_index = get_best_magazine_index()
	reload_old_rounds = magazine_rounds
	reload_new_rounds = spare_magazines[reload_index]
	reload_active = true
	reload_inserted = false
	reload_new_in_hand = false
	update_cartridges()
	return true

func update_reload_visuals(progress: float, swap_at: float, insert_at: float) -> void:
	if not reload_active:
		return
	if progress >= swap_at:
		reload_new_in_hand = true
	if progress >= insert_at and not reload_inserted:
		insert_magazine()
	update_cartridges()

func insert_magazine() -> void:
	if not reload_active or reload_inserted:
		return
	if reload_index < 0 or reload_index >= spare_magazines.size():
		return
	magazine_rounds = spare_magazines[reload_index]
	spare_magazines.remove_at(reload_index)
	if reload_old_rounds > 0:
		spare_magazines.append(reload_old_rounds)
	spare_magazines.sort()
	spare_magazines.reverse()
	reload_inserted = true
	reload_new_in_hand = true
	notify_changed()

func finish_reload() -> bool:
	if not reload_active:
		return false
	insert_magazine()
	var success := reload_inserted
	if success:
		feed_chamber()
	reset_reload()
	notify_changed()
	return success

func cancel_reload() -> void:
	if not reload_active:
		return
	# A magazine already inserted stays inserted.
	reset_reload()
	notify_changed()

func reset_reload() -> void:
	reload_active = false
	reload_inserted = false
	reload_new_in_hand = false
	reload_index = -1
	reload_old_rounds = 0
	reload_new_rounds = 0

func get_loaded_total() -> int:
	return magazine_rounds + (1 if chambered else 0)

func get_reserve_total() -> int:
	var total: int = 0
	for rounds in spare_magazines:
		total += rounds
	return total

func notify_changed() -> void:
	update_cartridges()
	changed.emit()

func setup_visuals() -> void:
	var shooting := get_parent()
	var player := shooting.get_parent()
	var shot_origin := shooting.get("shot_origin") as Node3D
	var rifle_root: Node = null
	if is_instance_valid(shot_origin):
		rifle_root = shot_origin.get_parent()
	var viewmodel := player.get_node_or_null("Head/RecoilPivot/WeaponSway")
	if rifle_root != null:
		if weapon_magazine == null:
			weapon_magazine = rifle_root.get_node_or_null("Magazine") as Node3D
		if weapon_cartridge == null:
			weapon_cartridge = rifle_root.get_node_or_null("Magazine/Cartridge") as Node3D
		if weapon_cartridge == null:
			weapon_cartridge = rifle_root.get_node_or_null("Cartridge") as Node3D
		if weapon_cartridge == null and weapon_magazine != null:
			weapon_cartridge = weapon_magazine.find_child("Cartridge*", true, false) as Node3D
	if hand_magazine == null and viewmodel != null:
		hand_magazine = viewmodel.find_child("MagazineInHand", true, false) as Node3D
	if hand_cartridge == null and hand_magazine != null:
		hand_cartridge = hand_magazine.find_child("Cartridge*", true, false) as Node3D
	if weapon_cartridge == null:
		push_warning("MagazineSystem: weapon Cartridge not found; assign if it exists.")
	if hand_cartridge == null:
		push_warning("MagazineSystem: MagazineInHand/Cartridge or Cartridge2 not found.")
	if auto_material:
		var shader := Shader.new()
		shader.code = CARTRIDGE_SHADER
		apply_cartridge_material(weapon_cartridge, shader, weapon_tip_at_max)
		apply_cartridge_material(hand_cartridge, shader, hand_tip_at_max)
	update_cartridges()

func apply_cartridge_material(node: Node3D, shader: Shader, tip_at_max: bool) -> void:
	if not is_instance_valid(node):
		return
	if node is MeshInstance3D:
		var mesh_node := node as MeshInstance3D
		if mesh_node.mesh != null:
			var bounds := mesh_node.get_aabb()
			var axis := Vector3.RIGHT
			if bounds.size.y >= bounds.size.x and bounds.size.y >= bounds.size.z:
				axis = Vector3.UP
			elif bounds.size.z >= bounds.size.x and bounds.size.z >= bounds.size.y:
				axis = Vector3(0.0, 0.0, 1.0)
			var material := ShaderMaterial.new()
			material.shader = shader
			material.set_shader_parameter("long_axis", axis)
			material.set_shader_parameter("axis_min", bounds.position.dot(axis))
			material.set_shader_parameter("axis_size", maxf(bounds.size.dot(axis), 0.0001))
			material.set_shader_parameter("tip_at_max", tip_at_max)
			mesh_node.material_override = material
	for child in node.get_children():
		if child is Node3D:
			apply_cartridge_material(child as Node3D, shader, tip_at_max)

func update_cartridges() -> void:
	var hand_rounds := magazine_rounds
	if reload_active:
		hand_rounds = reload_new_rounds if reload_new_in_hand else reload_old_rounds
	if is_instance_valid(weapon_cartridge):
		var magazine_visible := true
		if is_instance_valid(weapon_magazine):
			magazine_visible = weapon_magazine.visible
		weapon_cartridge.visible = magazine_rounds > 0 and magazine_visible
	if is_instance_valid(hand_cartridge):
		# The parent magazine's own visibility is controlled by the animation.
		hand_cartridge.visible = hand_rounds > 0
