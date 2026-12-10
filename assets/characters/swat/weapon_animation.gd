extends AnimationTree

@export var aim_duration: float = 0.25
@export var aim_walk_strength: float = 0.20
@export var aim_walk_smooth: float = 10.0
@export var aim_walk_speed: float = 0.65
@export var visual_recoil: Node3D
@export var visual_interval: float = 0.14
@export var weapon_flashlight: Node3D

@export_group("Reload Timing")
# Normalized positions of the 3.5-second reload animation.
@export_range(0.0, 1.0, 0.001) var reload_hand_swap_at: float = 0.4
@export_range(0.0, 1.0, 0.001) var reload_insert_at: float = 0.5714

var aim_walk_weight: float = 0.0
var active_action: StringName = &""
var pending_action: StringName = &""
var weapon_equipped: bool = true
var visual_timer: float = 0.0
var aim_time: float = 0.0
var player: CharacterBody3D
var playback: AnimationNodeStateMachinePlayback
var ammo: Node
var action_seen: bool = false
var action_progress: float = 0.0
var action_wait: float = 0.0

func _ready() -> void:
	add_to_group("weapon_animation")
	var node: Node = get_parent()
	while node != null:
		if node is CharacterBody3D:
			player = node as CharacterBody3D
			break
		node = node.get_parent()
	if player != null:
		ammo = player.get_node_or_null("WeaponShooting/MagazineSystem")
	if ammo == null:
		push_warning("MagazineSystem not found")
	active = false
	setup_aim()
	callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	active = true
	playback = get("parameters/playback") as AnimationNodeStateMachinePlayback
	if playback == null:
		push_error("WeaponAnimation: state machine playback not found")
		set_process(false)
		return
	set("parameters/aim/Hold/scale", 0.0)
	playback.start("idle")
	if weapon_flashlight != null:
		weapon_flashlight.hide()

func setup_aim() -> void:
	var machine := tree_root.duplicate() as AnimationNodeStateMachine
	var blend := AnimationNodeBlendTree.new()
	var animation := AnimationNodeAnimation.new()
	animation.animation = &"aim"
	var seek := AnimationNodeTimeSeek.new()
	var hold := AnimationNodeTimeScale.new()
	var walk := AnimationNodeAnimation.new()
	walk.animation = &"walk"
	var walk_scale := AnimationNodeTimeScale.new()
	var add := AnimationNodeAdd2.new()
	blend.add_node("AimAnimation", animation)
	blend.add_node("Seek", seek)
	blend.add_node("Hold", hold)
	blend.add_node("WalkAnimation", walk)
	blend.add_node("WalkScale", walk_scale)
	blend.add_node("Add", add)
	var ap := get_node(anim_player) as AnimationPlayer
	var walk_anim := ap.get_animation("walk")
	add.filter_enabled = true
	for i in range(walk_anim.get_track_count()):
		var path: NodePath = walk_anim.track_get_path(i)
		if str(path).ends_with("WeaponPivot:position") or str(path).ends_with("WeaponPivot:rotation"):
			add.set_filter_path(path, true)
	blend.connect_node("Seek", 0, "AimAnimation")
	blend.connect_node("Hold", 0, "Seek")
	blend.connect_node("WalkScale", 0, "WalkAnimation")
	blend.connect_node("Add", 0, "Hold")
	blend.connect_node("Add", 1, "WalkScale")
	blend.connect_node("output", 0, "Add")
	machine.replace_node("aim", blend)
	tree_root = machine

func _process(delta: float) -> void:
	if player == null or playback == null:
		return
	if bool(player.get("dead")) or not player.is_physics_processing():
		if active_action == &"reload" and ammo != null:
			ammo.call("cancel_reload")
		active_action = &""
		pending_action = &""
		return
	visual_timer = maxf(visual_timer - delta, 0.0)
	# Advance special actions separately, without restarting their animations.
	if active_action != &"":
		advance_action(delta)
		return
	var input_enabled := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if weapon_flashlight != null:
		if weapon_equipped and pending_action != &"unequip":
			if input_enabled and Input.is_action_just_pressed("flashlight"):
				weapon_flashlight.visible = not weapon_flashlight.visible
		else:
			weapon_flashlight.hide()
	if not weapon_equipped:
		if input_enabled and Input.is_action_just_pressed("equip"):
			start_action(&"equip")
			advance_action(delta)
		else:
			advance(delta)
		return
	if pending_action == &"" and input_enabled:
		if Input.is_action_just_pressed("unequip"):
			pending_action = &"unequip"
			if weapon_flashlight != null:
				weapon_flashlight.hide()
		elif Input.is_action_just_pressed("reload"):
			if ammo != null and bool(ammo.call("can_reload")):
				pending_action = &"reload"
		elif Input.is_action_just_pressed("check_ammo"):
			pending_action = &"check_ammo"
	var aiming := input_enabled and Input.is_action_pressed("aim") and pending_action == &""
	var target_time := aim_duration if aiming else 0.0
	aim_time = move_toward(aim_time, target_time, delta)
	set("parameters/aim/Seek/seek_request", aim_time)
	var real_velocity := player.get_real_velocity()
	var horizontal_speed := Vector2(real_velocity.x, real_velocity.z).length()
	var target_weight := aim_walk_strength if aiming and horizontal_speed > 0.15 else 0.0
	aim_walk_weight = lerpf(aim_walk_weight, target_weight, 1.0 - exp(-aim_walk_smooth * delta))
	set("parameters/aim/Add/add_amount", aim_walk_weight)
	set("parameters/aim/WalkScale/scale", aim_walk_speed)
	if pending_action != &"" and aim_time <= 0.0:
		var requested := pending_action
		pending_action = &""
		if requested == &"reload":
			if ammo == null or not bool(ammo.call("begin_reload")):
				advance(delta)
				return
		aim_walk_weight = 0.0
		set("parameters/aim/Add/add_amount", 0.0)
		start_action(requested)
		advance_action(delta)
		return
	var target: StringName = &"aim" if aiming or aim_time > 0.0 else get_movement_state()
	if playback.get_current_node() != target:
		playback.travel(target)
	advance(delta)

func start_action(action: StringName) -> void:
	active_action = action
	action_seen = false
	action_progress = 0.0
	action_wait = 0.0
	playback.travel(action)

func advance_action(delta: float) -> void:
	advance(delta)
	var current := playback.get_current_node()
	if current == active_action:
		action_seen = true
		var length := playback.get_current_length()
		var position_in_clip := playback.get_current_play_position()
		if length <= 0.0001:
			return
		action_progress = clampf(position_in_clip / length, 0.0, 1.0)
		if active_action == &"reload" and ammo != null:
			ammo.call("update_reload_visuals", action_progress, minf(reload_hand_swap_at, reload_insert_at), reload_insert_at)
		if position_in_clip >= length - 0.001:
			finish_action()
	elif action_seen:
		# Handles a graph with an automatic exit at the end of the clip.
		if action_progress >= 0.95:
			finish_action()
		else:
			push_warning("WeaponAnimation: action interrupted early: " + str(active_action))
			if active_action == &"reload" and ammo != null:
				# If insertion happened, keep that magazine and finish the chamber update.
				if bool(ammo.get("reload_inserted")):
					ammo.call("finish_reload")
				else:
					ammo.call("cancel_reload")
			active_action = &""
	else:
		action_wait += delta
		if action_wait > 2.0:
			push_warning("WeaponAnimation: cannot enter state " + str(active_action))
			if active_action == &"reload" and ammo != null:
				ammo.call("cancel_reload")
			active_action = &""

func finish_action() -> void:
	match active_action:
		&"unequip":
			weapon_equipped = false
			if weapon_flashlight != null:
				weapon_flashlight.hide()
		&"equip":
			weapon_equipped = true
		&"reload":
			if ammo != null:
				ammo.call("finish_reload")
	active_action = &""

func get_movement_state() -> StringName:
	if player == null or bool(player.get("dead")) or not player.is_physics_processing():
		return &"idle"
	var real_velocity := player.get_real_velocity()
	var speed := Vector2(real_velocity.x, real_velocity.z).length()
	if speed <= 0.15:
		return &"idle"
	if bool(player.call("is_sprint_active")):
		return &"run"
	return &"walk"

# Retained for compatibility. Do not call from _process: shooting is procedural.
func update_fire_animation(blocked: bool) -> bool:
	var current := playback.get_current_node()
	var held := Input.is_action_pressed("fire") and not blocked
	if ammo != null:
		held = held and bool(ammo.call("can_fire"))
	var finished := playback.get_current_play_position() >= playback.get_current_length() - 0.001
	match current:
		&"shot":
			if finished:
				playback.travel(&"fire_start" if held else get_movement_state())
			return true
		&"fire_start":
			if finished:
				playback.travel(&"fire_loop" if held else &"fire_end")
			return true
		&"fire_loop":
			if not held:
				playback.travel(&"fire_end")
			return true
		&"fire_end":
			if finished:
				playback.travel(get_movement_state())
			return true
	if not blocked and aim_time <= 0.0 and current in [&"idle", &"walk", &"run"] and held:
		playback.travel(&"shot")
		return true
	return false
