extends StaticBody3D

signal bomb_planted

@export var plant_time: float = 4.0

var progress: float = 0.0
var planted: bool = false
var being_planted: bool = false

var interacting_player: Node3D = null
var previous_noise: float = 0.0


func hold_interact(
	player: Node3D,
	delta: float
) -> void:

	if planted:
		return

	if not being_planted:

		being_planted = true
		interacting_player = player

		previous_noise = player.noise_level

		print("PLANTING STARTED")

	progress = minf(
		progress + delta,
		plant_time
	)

	player.noise_level = maxf(
		player.noise_level,
		3.0
	)

	if progress >= plant_time:

		planted = true

		stop_planting()

		print("EXPLOSIVES ARMED")

		bomb_planted.emit()


func hold_cancel() -> void:

	if being_planted:
		print("PLANTING CANCELLED")

	stop_planting()

	if not planted:
		progress = 0.0


func stop_planting() -> void:

	if is_instance_valid(interacting_player):

		interacting_player.noise_level = previous_noise

	interacting_player = null
	being_planted = false


func get_progress() -> float:

	return clampf(
		progress / maxf(plant_time, 0.001),
		0.0,
		1.0
	)
