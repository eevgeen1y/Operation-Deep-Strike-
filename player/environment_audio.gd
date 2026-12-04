extends Node3D

@export var audio_bus: StringName = &"WorldSFX"
@export_flags_3d_physics var geometry_mask: int = 1
@export_range(2.0, 25.0, 0.5) var scan_distance := 10.0
@export_range(0.05, 1.0, 0.05) var scan_interval := 0.15
@export_range(0.0, 0.5, 0.01) var indoor_wet := 0.22
@export_range(0.0, 0.15, 0.01) var outdoor_wet := 0.02
@export_range(1.0, 15.0, 0.5) var smooth_speed := 4.0

@onready var player: CharacterBody3D = get_parent() as CharacterBody3D
@onready var camera: Camera3D = player.get_node_or_null("Head/Camera3D") as Camera3D
var reverb: AudioEffectReverb
var scan_timer := 0.0
var target_wet := 0.0
var target_room := 0.35
var target_predelay := 20.0
var excluded: Array[RID] = []

func _ready() -> void:
	var bus_idx: int = AudioServer.get_bus_index(audio_bus)
	if bus_idx < 0 or camera == null:
		push_warning("EnvironmentAudio: create WorldSFX bus and attach node to PLAYER")
		set_physics_process(false)
		return
	excluded.append(player.get_rid())
	for i in range(AudioServer.get_bus_effect_count(bus_idx)):
		var effect: AudioEffect = AudioServer.get_bus_effect(bus_idx, i)
		if effect is AudioEffectReverb and effect.resource_name == "DynamicEnvironmentReverb":
			reverb = effect as AudioEffectReverb
			break
	if reverb == null:
		reverb = AudioEffectReverb.new()
		reverb.resource_name = "DynamicEnvironmentReverb"
		AudioServer.add_bus_effect(bus_idx, reverb)
	reverb.dry = 1.0
	reverb.wet = 0.0
	reverb.room_size = 0.35
	reverb.damping = 0.6
	reverb.predelay_msec = 20.0
	reverb.predelay_feedback = 0.0

func _physics_process(delta: float) -> void:
	scan_timer -= delta
	if scan_timer <= 0.0:
		scan_timer = scan_interval
		_update_acoustic_space()
	var weight: float = 1.0 - exp(-smooth_speed * delta)
	reverb.wet = lerpf(reverb.wet, target_wet, weight)
	reverb.room_size = lerpf(reverb.room_size, target_room, weight)
	reverb.predelay_msec = lerpf(reverb.predelay_msec, target_predelay, weight)

func _update_acoustic_space() -> void:
	var origin: Vector3 = camera.global_position
	var roof_hits := 0
	var wall_hits := 0
	var distance_sum := 0.0
	# Three vertical probes reduce abrupt changes at doorways and roof edges.
	for offset in [Vector3.ZERO, Vector3(0.3, 0.0, 0.0), Vector3(-0.3, 0.0, 0.0)]:
		var start: Vector3 = origin + offset
		var hit: Dictionary = _probe(start, Vector3.UP, scan_distance)
		if not hit.is_empty():
			roof_hits += 1
			distance_sum += start.distance_to(hit["position"])
	# Eight horizontal probes estimate enclosure independently of look direction.
	for i in range(8):
		var angle: float = TAU * float(i) / 8.0
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var hit: Dictionary = _probe(origin, direction, scan_distance)
		if not hit.is_empty():
			wall_hits += 1
			distance_sum += origin.distance_to(hit["position"])
	var roof_weight: float = float(roof_hits) / 3.0
	var enclosure: float = float(wall_hits) / 8.0
	var indoor_weight: float = roof_weight * lerpf(0.15, 1.0, enclosure)
	var hits: int = roof_hits + wall_hits
	var mean_distance: float = distance_sum / float(maxi(hits, 1))
	var size_weight: float = clampf(mean_distance / scan_distance, 0.0, 1.0)
	target_wet = lerpf(outdoor_wet * enclosure, indoor_wet, indoor_weight)
	target_room = lerpf(0.22, 0.75, size_weight)
	target_predelay = lerpf(8.0, 45.0, size_weight)

func _probe(origin: Vector3, direction: Vector3, distance: float) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * distance, geometry_mask, excluded)
	query.collide_with_areas = false
	return get_world_3d().direct_space_state.intersect_ray(query)

func _exit_tree() -> void:
	if is_instance_valid(reverb):
		reverb.wet = 0.0
