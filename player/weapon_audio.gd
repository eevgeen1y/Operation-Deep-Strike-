extends Node

@export_group("Звуки автомата")
@export var shot_sounds: Array[AudioStream] = []
@export var draw_sound: AudioStream
@export var reload_sound: AudioStream
@export var reload_empty_sound: AudioStream
@export var dry_fire_sound: AudioStream
@export var aim_in_sound: AudioStream
@export var aim_out_sound: AudioStream

@export_group("Громкость и вариации")
@export_range(-40.0, 0.0, 0.5) var shot_volume_db := -12.0
@export_range(-40.0, 0.0, 0.5) var action_volume_db := -16.0
@export_range(-40.0, 0.0, 0.5) var aim_volume_db := -22.0
@export_range(-40.0, 0.0, 0.5) var dry_fire_volume_db := -18.0
@export_range(1.0, 1.2, 0.01) var shot_pitch_variation := 1.04
@export_range(1, 16, 1) var shot_polyphony := 8
@export var audio_bus: StringName = &"Master"

@export_group("Синхронизация перезарядки")
@export_range(0.5, 1.5, 0.01) var reload_full_speed := 0.90
@export_range(0.0, 1.0, 0.01) var reload_full_delay := 0.0
@export_range(0.0, 1.0, 0.01) var reload_empty_delay := 0.25

var pending_reload: AudioStream
var pending_reload_time := 0.0
var pending_reload_speed := 1.0

var weapons: Node
var player: Node
var fps_rig: Node
var current_weapon := "knife"
var shot_player: AudioStreamPlayer
var action_player: AudioStreamPlayer
var aim_player: AudioStreamPlayer
var click_player: AudioStreamPlayer
var was_aiming := false
var dry_latched := false

func _ready() -> void:
	weapons = get_parent()
	player = weapons.get_parent()
	var selected: Variant = weapons.get("current")
	if selected != null:
		current_weapon = String(selected)
	# FPSRig обновляет last_aim_allowed с приоритетом 10.
	process_priority = 20
	shot_player = _make_player("ShotAudio", shot_volume_db, shot_polyphony)
	action_player = _make_player("ActionAudio", action_volume_db)
	aim_player = _make_player("AimAudio", aim_volume_db)
	click_player = _make_player("DryFireAudio", dry_fire_volume_db)
	var randomizer := AudioStreamRandomizer.new()
	randomizer.random_pitch = shot_pitch_variation
	var index := 0
	for stream in shot_sounds:
		if stream != null:
			randomizer.add_stream(index, stream)
			index += 1
	if index > 0:
		shot_player.stream = randomizer
	else:
		push_warning("WeaponAudio: assign Shot Sounds")
	add_to_group("arms")
	add_to_group("weapon_audio")

func _make_player(node_name: String, volume: float, polyphony: int = 1) -> AudioStreamPlayer:
	var audio := AudioStreamPlayer.new()
	audio.name = node_name
	audio.bus = audio_bus
	audio.volume_db = volume
	audio.max_polyphony = polyphony
	add_child(audio)
	return audio

func _process(delta: float) -> void:
	if pending_reload != null:
		pending_reload_time -= delta
		if current_weapon != "rifle" or not bool(weapons.get("reloading")):
			pending_reload = null
		elif pending_reload_time <= 0.0:
			_play(action_player, pending_reload, pending_reload_speed)
			pending_reload = null
	if not Input.is_action_pressed("fire"):
		dry_latched = false
	if current_weapon != "rifle":
		return
	if not is_instance_valid(fps_rig):
		fps_rig = player.find_child("FPSRig", true, false)
	var aiming_now: bool = bool(player.get("aiming"))
	if is_instance_valid(fps_rig):
		aiming_now = aiming_now and bool(fps_rig.get("last_aim_allowed"))
	if bool(weapons.get("reloading")):
		aiming_now = false
	if aiming_now != was_aiming:
		was_aiming = aiming_now
		_play(aim_player, aim_in_sound if aiming_now else aim_out_sound)

func on_switch(id: String) -> void:
	pending_reload = null
	current_weapon = id
	action_player.stop()
	aim_player.stop()
	click_player.stop()
	was_aiming = false
	dry_latched = false
	if id == "rifle":
		_play(action_player, draw_sound)

func on_fire(_kick: float) -> void:
	if current_weapon == "rifle" and shot_player.stream != null:
		shot_player.play()

func on_reload(_duration: float) -> void:
	if current_weapon != "rifle":
		return
	# Событие вызывается до замены патронов в магазине.
	var inventory: Variant = weapons.get("ammo")
	var empty := false
	if inventory is Dictionary and inventory.has(current_weapon):
		empty = int(inventory[current_weapon].get("mag", 1)) == 0
	var stream: AudioStream = reload_empty_sound if empty and reload_empty_sound != null else reload_sound
	# Не накладываем шорох выхода из ADS на начало перезарядки.
	was_aiming = false
	aim_player.stop()
	pending_reload = null
	if stream == null:
		return
	action_player.stop()
	var delay: float = reload_empty_delay if empty else reload_full_delay
	var speed: float = 1.0 if empty else reload_full_speed
	if delay > 0.0:
		pending_reload = stream
		pending_reload_time = delay
		pending_reload_speed = speed
	else:
		_play(action_player, stream, speed)

func on_dry_fire() -> void:
	if current_weapon != "rifle" or dry_latched:
		return
	dry_latched = true
	_play(click_player, dry_fire_sound)

func on_melee() -> void:
	pass

func _play(audio: AudioStreamPlayer, stream: AudioStream, speed: float = 1.0) -> void:
	if stream == null:
		return
	audio.stop()
	audio.stream = stream
	audio.pitch_scale = speed
	audio.play()
