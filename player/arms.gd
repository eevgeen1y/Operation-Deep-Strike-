extends Node3D

# Одна модель, один скелет. Оружие наследует трансформацию RightHand.
# Без независимого sway, FPS-скелета, IK, SubViewport и процедурных пальцев.
class GripPoseModifier extends SkeletonModifier3D:
	var rotations: Dictionary = {}

	func _process_modification_with_delta(_delta: float) -> void:
		var sk := get_skeleton()
		if sk == null:
			return
		for index in rotations:
			sk.set_bone_pose_rotation(int(index), rotations[index])

const SCENES := {
	"knife": "res://weapons/knife.tscn",
	"pistol": "res://weapons/pistol.tscn",
	"pistol_s": "res://weapons/pistol_s.tscn",
	"rifle": "res://weapons/rifle.tscn",
}

@export_group("Поза рук основного скелета")
@export var lock_arm_pose := true
@export var base_pose_animation := "idle/mixamo_com"
@export var base_pose_time := 0.0

var player: CharacterBody3D
var head: Node3D
var cam: Camera3D
var skeleton: Skeleton3D
var body_anim: AnimationPlayer
var socket: BoneAttachment3D
var pose_modifier: GripPoseModifier
var weapon: Node3D
var mount: Node3D
var current := "knife"
var models: Dictionary = {}

func _ready() -> void:
	add_to_group("arms")
	head = get_parent() as Node3D
	player = head.get_parent() as CharacterBody3D
	cam = head.get_node_or_null("Camera3D") as Camera3D
	skeleton = player.get_node_or_null("CharacterModel/character/SWAT/GeneralSkeleton") as Skeleton3D
	body_anim = player.get_node_or_null("CharacterModel/character/AnimationPlayer") as AnimationPlayer
	if skeleton == null or skeleton.find_bone("RightHand") < 0:
		push_error("Arms: GeneralSkeleton / RightHand not found")
		set_process(false)
		return
	var mesh := skeleton.get_node_or_null("ArmsMesh") as Node3D
	if mesh != null:
		mesh.hide()
	var old_model := get_node_or_null("ArmsModel") as Node3D
	if old_model != null:
		old_model.hide()
	for child in skeleton.get_children():
		if child is SkeletonModifier3D and String(child.name) in ["RightArmIK", "LeftArmIK", "RightWristRotation", "LeftWristRotation", "RightWristDirect", "LeftWristDirect"]:
			child.active = false

	socket = skeleton.get_node_or_null("WeaponSocket") as BoneAttachment3D
	if socket == null:
		socket = BoneAttachment3D.new()
		socket.name = "WeaponSocket"
		skeleton.add_child(socket)
	socket.bone_name = "RightHand"
	socket.override_pose = false

	pose_modifier = GripPoseModifier.new()
	pose_modifier.name = "FixedGripPose"
	skeleton.add_child(pose_modifier)
	for id in SCENES:
		var model := socket.get_node_or_null(String(id)) as Node3D
		if model != null:
			models[id] = model
			model.hide()
	_set_weapon(current)

# Только ветви рук: плечи, предплечья, кисти и все пальцы.
func _is_arm_bone(index: int) -> bool:
	var parent := index
	while parent >= 0:
		if String(skeleton.get_bone_name(parent)) in ["LeftShoulder", "RightShoulder", "LeftUpperArm", "RightUpperArm"]:
			return true
		parent = skeleton.get_bone_parent(parent)
	return false

func _read_pose(clip: String, time: float, out: Dictionary) -> void:
	if body_anim == null or not body_anim.has_animation(clip):
		return
	var animation := body_anim.get_animation(clip)
	for track in range(animation.get_track_count()):
		if animation.track_get_type(track) != Animation.TYPE_ROTATION_3D or animation.track_get_key_count(track) == 0:
			continue
		var path := animation.track_get_path(track)
		if path.get_subname_count() == 0:
			continue
		var index := skeleton.find_bone(String(path.get_subname(path.get_subname_count() - 1)))
		if index < 0 or not _is_arm_bone(index):
			continue
		out[index] = animation.rotation_track_interpolate(track, clampf(time, 0.0, animation.length))

func _load_grip_pose() -> void:
	var rotations: Dictionary = {}
	# Для костей без трека используем исходную локальную ориентацию.
	for index in range(skeleton.get_bone_count()):
		if _is_arm_bone(index):
			rotations[index] = skeleton.get_bone_rest(index).basis.get_rotation_quaternion()
	_read_pose(base_pose_animation, base_pose_time, rotations)
	# Пользовательский кадр из обычной библиотеки AnimationPlayer.
	_read_pose("grip_" + current, 0.0, rotations)
	pose_modifier.rotations = rotations
	pose_modifier.active = lock_arm_pose

func _set_weapon(id: String) -> void:
	if not is_instance_valid(socket) or not SCENES.has(id):
		return
	if is_instance_valid(weapon):
		weapon.hide()
	current = id
	weapon = models.get(id) as Node3D
	if not is_instance_valid(weapon):
		var scene := load(SCENES[id]) as PackedScene
		if scene == null:
			push_error("Arms: weapon scene not found: " + id)
			return
		weapon = scene.instantiate() as Node3D
		weapon.name = id
		socket.add_child(weapon)
		models[id] = weapon
		# Без сохранённой в сцене позиции — временная, ненастроенная модель.
	weapon.show()
	mount = weapon.get_node_or_null("LightMount") as Node3D
	_load_grip_pose()

# Интерфейс существующего weapons.gd сохранён.
func on_switch(id: String) -> void:
	_set_weapon(id)

func on_fire(_kick: float) -> void:
	if is_instance_valid(weapon) and weapon.has_method("on_fire"):
		weapon.call("on_fire")

func on_reload(length: float) -> void:
	if is_instance_valid(weapon) and weapon.has_method("on_reload"):
		weapon.call("on_reload", length)

func on_melee() -> void:
	# Временная статичная поза; анимация удара будет отдельным этапом.
	pass

func _process(_delta: float) -> void:
	if not is_instance_valid(weapon):
		return
	var carrying: bool = player.get("carried") != null
	weapon.visible = not carrying
	pose_modifier.active = lock_arm_pose and not carrying
	var fl := head.get_node_or_null("Flashlight") as Node3D
	var sp := head.get_node_or_null("FlashlightSpill") as Node3D
	if fl == null:
		return
	if is_instance_valid(mount) and not carrying:
		var target := mount.global_transform.orthonormalized()
		if cam != null and cam.global_position.distance_squared_to(target.origin) > 0.000001:
			var query := PhysicsRayQueryParameters3D.create(cam.global_position, target.origin)
			query.collision_mask = 1
			query.exclude = [player.get_rid()]
			var hit := get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty():
				target.origin = hit["position"] + hit["normal"] * 0.25
		fl.global_transform = target
	else:
		var camera_offset: Vector3 = player.get("cam_offset")
		fl.transform = Transform3D(Basis.IDENTITY, camera_offset + Vector3(0.0, 0.05, 0.0))
	if sp != null:
		sp.global_transform = fl.global_transform
