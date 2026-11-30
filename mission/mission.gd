extends Node

enum Mode { STEALTH, LOUD, ENDED }

@export var wagon: StaticBody3D
@export var extraction: Area3D
@export var loud_time := 90.0     # секунд до сирены после тревоги
@export var bomb_time := 30.0     # секунд на побег после закладки

var mode := Mode.STEALTH
var hud: Node
var player: Node3D
var bomb_done := false
var bomb_left := 0.0
var loud_left := 0.0


func _ready() -> void:
	add_to_group("mission")
	await get_tree().process_frame
	hud = get_tree().get_first_node_in_group("hud")
	player = get_tree().get_first_node_in_group("player")
	wagon.bomb_planted.connect(_on_bomb_planted)


func _on_bomb_planted() -> void:
	bomb_done = true
	bomb_left = bomb_time
	hud.show_banner("БОМБА АКТИВИРОВАНА\nУходите!", 3.0)


func _process(delta: float) -> void:
	if mode == Mode.ENDED or hud == null:
		return

	hud.set_progress(wagon.get_progress())
	var left := get_tree().get_nodes_in_group("enemies").size()
	var lines: Array[String] = []

	if mode == Mode.STEALTH:
		lines.append(("[x] " if left == 0 else "[ ] ") + "Охрана (осталось %d), необязательно" % left)
	else:
		loud_left -= delta
		lines.append("СИРЕНА ЧЕРЕЗ: %d с" % ceili(loud_left))
		if loud_left <= 0.0:
			_finish("ПОДКРЕПЛЕНИЕ ПРИБЫЛО\nМиссия провалена\n\nR - заново")
			return

	lines.append(("[x] " if bomb_done else "[ ] ") + "Заложить взрывчатку")

	if bomb_done:
		bomb_left -= delta
		lines.append("[ ] УЙТИ В ЭВАКУАЦИЮ: взрыв через %d с" % ceili(bomb_left))
		if extraction.overlaps_body(player):
			_finish("МИССИЯ ВЫПОЛНЕНА\n\nR - заново")
			return
		if bomb_left <= 0.0:
			_finish("ВЗРЫВ\nВы не успели уйти\n\nR - заново")
			return
	else:
		lines.append("[ ] Эвакуация (после закладки)")

	hud.set_objective("\n".join(lines))


func on_alert() -> void:
	if mode == Mode.STEALTH:
		_go_loud()


func _go_loud() -> void:
	mode = Mode.LOUD
	loud_left = loud_time
	get_tree().call_group("enemies", "force_alert")
	hud.show_banner("ВАС ОБНАРУЖИЛИ")


func _finish(text: String) -> void:
	mode = Mode.ENDED
	hud.show_end(text)
	hud.set_progress(0.0)
	player.set_physics_process(false)
	get_tree().call_group("enemies", "set_physics_process", false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	if mode == Mode.ENDED and event is InputEventKey and event.pressed and event.keycode == KEY_R:
		get_tree().reload_current_scene()

func on_player_dead() -> void:
	if mode != Mode.ENDED:
		_finish("ВЫ ПОГИБЛИ\n\nR - заново")
