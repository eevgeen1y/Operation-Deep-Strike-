extends StaticBody3D

signal bomb_planted

@export var plant_time := 4.0

var progress := 0.0
var planted := false
var being_planted := false


func hold_interact(player: Node3D, delta: float) -> void:
	if planted:
		return
	being_planted = true
	progress += delta
	player.noise_level = max(player.noise_level, 3.0)   # возня слышна рядом
	if progress >= plant_time:
		planted = true
		being_planted = false
		print("Взрывчатка заложена")
		bomb_planted.emit()


func hold_cancel() -> void:
	being_planted = false
	if not planted:
		progress = 0.0   # отпустил E или отвёл взгляд: закладка сбрасывается


func get_progress() -> float:
	return clampf(progress / plant_time, 0.0, 1.0)
