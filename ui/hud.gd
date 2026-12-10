extends Control

@onready var rec_label: Label = $RecLabel
@onready var time_label: Label = $TimeLabel
@onready var date_label: Label = $DateLabel
@onready var objective_label: Label = $ObjectiveLabel
@onready var plant_bar: ProgressBar = $PlantBar
@onready var end_label: Label = $EndLabel

@onready var signal_loss: CanvasLayer = $"../../SignalLoss"
@onready var signal_black: ColorRect = $"../../SignalLoss/Black"
@onready var signal_noise: ColorRect = $"../../SignalLoss/Noise"
@onready var disconnect_label: Label = $"../../SignalLoss/DisconnectLabel"

@onready var chip_small: TextureRect = $"../../Lens/ChipSmall"
@onready var chip_big: TextureRect = $"../../Lens/ChipBig"
@onready var blood_1: TextureRect = $"../../Lens/Blood1"
@onready var blood_2: TextureRect = $"../../Lens/Blood2"

@onready var fx: ColorRect = $"../../Effect/ColorRect"


@export_group("Lens Damage")
@export var damage_fade_speed: float = 10.0

@export_group("Signal Connection")
@export var connecting_duration: float = 3.6
@export var connecting_dot_interval: float = 0.4
@export var connection_delay: float = 0.3
@export var connection_hold: float = 0.8
@export var connection_fade: float = 0.6

@export_group("Signal Loss")
@export var disconnect_delay: float = 1.15
@export var blackout_duration: float = 0.35
@export var noise_fade_duration: float = 0.75
@export var residual_noise: float = 0.13


var elapsed: float = 0.0
var ended: bool = false
var damage_stage: int = 0

var chip_small_target: float = 0.0
var chip_big_target: float = 0.0
var blood_1_target: float = 0.0
var blood_2_target: float = 0.0

var banner_id: int = 0
var signal_loss_active: bool = false

var connection_active: bool = false
var connection_tween: Tween

var noise_material: ShaderMaterial


# ---------- INITIALIZATION ----------

func _ready() -> void:

	add_to_group("hud")

	if fx.material != null:
		fx.material = fx.material.duplicate()

	set_damage_stage(0)

	set_lens_opacity(chip_small, 0.0)
	set_lens_opacity(chip_big, 0.0)
	set_lens_opacity(blood_1, 0.0)
	set_lens_opacity(blood_2, 0.0)

	var dt := Time.get_datetime_dict_from_system()

	date_label.text = "%04d-%02d-%02d  CAM-01" % [
		dt.year,
		dt.month,
		dt.day
	]

	plant_bar.hide()
	end_label.hide()

	signal_loss.visible = false

	signal_black.color = Color.BLACK
	signal_noise.color = Color.WHITE

	disconnect_label.hide()

	noise_material = signal_noise.material as ShaderMaterial

	if noise_material != null:
		noise_material = noise_material.duplicate() as ShaderMaterial
		signal_noise.material = noise_material

	signal_noise.visible = noise_material != null

	print("HUD INITIALIZED: ", get_path())

	# Включение камеры при запуске игры
	play_signal_connected()


# ---------- PROCESS ----------

func _process(delta: float) -> void:

	if not ended and not connection_active:

		elapsed += delta

		var h := int(elapsed / 3600.0)
		var m := int(elapsed / 60.0) % 60
		var s := int(elapsed) % 60

		time_label.text = "%02d:%02d:%02d" % [
			h, m, s
		]

		rec_label.visible = int(elapsed * 2.0) % 2 == 0

	update_lens_damage(delta)


# ---------- WEAPON COMPATIBILITY ----------

func set_weapon(
	_id: String,
	_wname: String,
	_mag: int,
	_mags: int,
	_melee: bool,
	_reloading: bool
) -> void:

	pass


# ---------- HEALTH ----------

func set_health(
	current_hp: float,
	maximum_hp: float
) -> void:

	var ratio: float = clampf(
		current_hp / maxf(maximum_hp, 0.001),
		0.0,
		1.0
	)

	var stage: int = 0

	if ratio <= 0.25:
		stage = 4

	elif ratio <= 0.5:
		stage = 3

	elif ratio <= 0.75:
		stage = 2

	elif ratio < 1.0:
		stage = 1

	set_damage_stage(stage)

	chip_small_target = clampf(
		(1.0 - ratio) / 0.5, 0.0, 1.0
	) * 0.45

	chip_big_target = clampf(
		(0.4 - ratio) / 0.3, 0.0, 1.0
	) * 0.40

	blood_1_target = clampf(
		(0.65 - ratio) / 0.35, 0.0, 1.0
	) * 0.35

	blood_2_target = clampf(
		(0.25 - ratio) / 0.2, 0.0, 1.0
	) * 0.45


# ---------- CAMERA DAMAGE ----------

func set_damage_stage(stage: int) -> void:

	damage_stage = clampi(stage, 0, 4)

	var material := fx.material as ShaderMaterial

	if material != null:
		material.set_shader_parameter(
			"stage",
			damage_stage
		)

	match damage_stage:

		0:
			chip_small_target = 0.0
			chip_big_target = 0.0
			blood_1_target = 0.0
			blood_2_target = 0.0

		1:
			chip_small_target = 0.3
			chip_big_target = 0.0
			blood_1_target = 0.0
			blood_2_target = 0.0

		2:
			chip_small_target = 0.75
			chip_big_target = 0.0
			blood_1_target = 0.3
			blood_2_target = 0.0

		3:
			chip_small_target = 1.0
			chip_big_target = 0.3
			blood_1_target = 0.8
			blood_2_target = 0.0

		4:
			chip_small_target = 1.0
			chip_big_target = 1.0
			blood_1_target = 1.0
			blood_2_target = 1.0

	print("CAMERA DAMAGE STAGE: ", damage_stage)


# ---------- SMOOTH LENS DAMAGE ----------

func update_lens_damage(delta: float) -> void:

	var weight: float = (
		1.0 - exp(-damage_fade_speed * delta)
	)

	fade_lens(chip_small, chip_small_target, weight)
	fade_lens(chip_big, chip_big_target, weight)
	fade_lens(blood_1, blood_1_target, weight)
	fade_lens(blood_2, blood_2_target, weight)


func fade_lens(
	layer: TextureRect,
	target: float,
	weight: float
) -> void:

	var opacity: float = lerpf(
		layer.self_modulate.a,
		target,
		weight
	)

	set_lens_opacity(layer, opacity)


func set_lens_opacity(
	layer: TextureRect,
	opacity: float
) -> void:

	var color := layer.self_modulate

	color.a = clampf(opacity, 0.0, 1.0)

	layer.self_modulate = color
	layer.visible = color.a > 0.005


# ---------- MISSION HUD ----------

func set_objective(text: String) -> void:

	if not ended:
		objective_label.text = text


func set_progress(value: float) -> void:

	plant_bar.visible = (
		not ended and value > 0.0 and value < 1.0
	)

	plant_bar.value = value * 100.0


func show_end(text: String) -> void:

	ended = true
	banner_id += 1

	cancel_connection()

	plant_bar.hide()

	end_label.text = text
	end_label.show()


func show_banner(
	text: String,
	seconds := 3.0
) -> void:

	if ended:
		return

	banner_id += 1

	var current_banner: int = banner_id

	end_label.text = text
	end_label.show()

	await get_tree().create_timer(seconds).timeout

	if not ended and current_banner == banner_id:
		end_label.hide()


# ---------- SIGNAL LABEL ----------

func setup_signal_label(
	text: String,
	color: Color,
	shadow: Color
) -> void:

	disconnect_label.text = text

	disconnect_label.add_theme_color_override(
		"font_color",
		color
	)

	disconnect_label.add_theme_color_override(
		"font_shadow_color",
		shadow
	)

	disconnect_label.add_theme_constant_override(
		"shadow_offset_x",
		2
	)

	disconnect_label.add_theme_constant_override(
		"shadow_offset_y",
		2
	)

	disconnect_label.self_modulate.a = 0.0
	disconnect_label.show()


# ---------- CAMERA CONNECTION ----------

func play_signal_connected() -> void:

	if connection_active or ended:
		return

	connection_active = true

	signal_black.color = Color.BLACK
	signal_noise.color = Color.WHITE

	setup_signal_label(
		"CONNECTING.",
		Color("#B6BEB8"),
		Color("#303830")
	)

	disconnect_label.self_modulate.a = 1.0

	if noise_material != null:
		noise_material.set_shader_parameter(
			"strength",
			residual_noise
		)

	signal_loss.visible = true

	connection_tween = create_tween()

	# Начальная задержка
	connection_tween.tween_interval(connection_delay)

	# Циклическая анимация точек
	connection_tween.tween_method(
		update_connecting_text,
		0.0,
		connecting_duration,
		connecting_duration
	)

	# Камера успешно подключена
	connection_tween.tween_callback(
		show_connected_text
	)

	connection_tween.tween_interval(connection_hold)

	# Всплеск помех перед появлением изображения
	if noise_material != null:

		connection_tween.tween_property(
			noise_material,
			"shader_parameter/strength",
			1.0,
			0.15
		)

	# Исчезновение надписи
	connection_tween.tween_property(
		disconnect_label,
		"self_modulate:a",
		0.0,
		0.15
	)

	# Плавное появление игрового мира
	connection_tween.tween_property(
		signal_black,
		"color:a",
		0.0,
		connection_fade
	)

	if noise_material != null:

		connection_tween.parallel().tween_property(
			noise_material,
			"shader_parameter/strength",
			0.0,
			connection_fade
		)

	connection_tween.tween_callback(
		finish_connection
	)


func finish_connection() -> void:

	connection_active = false

	signal_loss.visible = false
	disconnect_label.hide()

	print("CAM CONNECTED")


func cancel_connection() -> void:

	if not connection_active:
		return

	if connection_tween != null:
		connection_tween.kill()

	connection_active = false

	signal_loss.visible = false
	disconnect_label.hide()


# ---------- CAMERA DISCONNECTION ----------

func play_signal_loss() -> void:

	if signal_loss_active:
		return

	cancel_connection()

	signal_loss_active = true
	ended = true
	banner_id += 1

	end_label.hide()
	plant_bar.hide()
	objective_label.hide()

	rec_label.hide()
	time_label.hide()
	date_label.hide()

	signal_black.color = Color(0, 0, 0, 0)
	signal_noise.color = Color.WHITE

	setup_signal_label(
		"CAM DISCONNECTED",
		Color("#E51B13"),
		Color("#730900")
	)

	if noise_material != null:

		noise_material.set_shader_parameter(
			"strength",
			0.0
		)

	signal_loss.visible = true

	var tween := create_tween()

	# Ждём падения камеры
	tween.tween_interval(disconnect_delay)

	# Сильные помехи
	if noise_material != null:

		tween.tween_property(
			noise_material,
			"shader_parameter/strength",
			1.0,
			0.12
		)

		tween.parallel().tween_property(
			signal_black,
			"color:a",
			1.0,
			blackout_duration
		)

		# Остаточный шум
		tween.tween_property(
			noise_material,
			"shader_parameter/strength",
			residual_noise,
			noise_fade_duration
		)

	else:

		tween.tween_property(
			signal_black,
			"color:a",
			1.0,
			blackout_duration
		)

	# Красная надпись
	tween.tween_property(
		disconnect_label,
		"self_modulate:a",
		1.0,
		0.25
	)


func update_connecting_text(value: float) -> void:

	var dots: int = (
		int(value / maxf(connecting_dot_interval, 0.01)) % 3
	) + 1

	disconnect_label.text = (
		"CONNECTING" + ".".repeat(dots)
	)


func show_connected_text() -> void:

	setup_signal_label(
		"CAM CONNECTED",
		Color("#36D66E"),
		Color("#0B572A")
	)

	disconnect_label.self_modulate.a = 1.0
