extends Control

@onready var rec_label: Label = $RecLabel
@onready var time_label: Label = $TimeLabel
@onready var date_label: Label = $DateLabel
@onready var objective_label: Label = $ObjectiveLabel
@onready var plant_bar: ProgressBar = $PlantBar
@onready var end_label: Label = $EndLabel

@onready var chip_small: TextureRect = get_node("../../Lens/ChipSmall")
@onready var chip_big: TextureRect = get_node("../../Lens/ChipBig")
@onready var blood_1: TextureRect = get_node("../../Lens/Blood1")
@onready var blood_2: TextureRect = get_node("../../Lens/Blood2")

@onready var fx: ColorRect = get_node("../../Effect/ColorRect")

@onready var weapon_icon: TextureRect = $AmmoBox/WeaponIcon
@onready var ammo_label: Label = $AmmoBox/AmmoLabel

var elapsed := 0.0
var ended := false

var glow_t := 0.0
var is_reloading := false


func _ready() -> void:
	add_to_group("hud")

	if fx.material != null:
		fx.material = fx.material.duplicate()

	set_damage_stage(0)

	var dt := Time.get_datetime_dict_from_system()

	date_label.text = "%04d-%02d-%02d  CAM-01" % [
		dt.year,
		dt.month,
		dt.day
	]

	plant_bar.visible = false
	end_label.visible = false

	print("HUD INITIALIZED")


func _process(delta: float) -> void:
	elapsed += delta

	var h := int(elapsed / 3600.0)
	var m := int(elapsed / 60.0) % 60
	var s := int(elapsed) % 60

	time_label.text = "%02d:%02d:%02d" % [h, m, s]

	rec_label.visible = int(elapsed * 2.0) % 2 == 0

	glow_t += delta

	var pulse := 0.85 + 0.15 * sin(glow_t * 3.0)

	weapon_icon.modulate = Color(
		0.6,
		1.0,
		0.7,
		0.45 if is_reloading else pulse
	)


# ---------- WEAPON HUD ----------

func set_weapon(
	id: String,
	wname: String,
	mag: int,
	mags: int,
	melee: bool,
	reloading: bool
) -> void:

	var path := "res://ui/icons/%s.png" % id

	weapon_icon.texture = (
		load(path)
		if ResourceLoader.exists(path)
		else null
	)

	is_reloading = reloading
	ammo_label.modulate = Color.WHITE

	if melee:
		ammo_label.text = wname

	elif reloading:
		ammo_label.text = "RELOADING"

	else:
		ammo_label.text = "%d  |  %d" % [mag, mags]

		if mag <= 3:
			ammo_label.modulate = Color(
				1.0, 0.35, 0.3
			)


# ---------- CAMERA DAMAGE ----------

func set_damage_stage(stage: int) -> void:

	stage = clampi(stage, 0, 4)

	var material := fx.material as ShaderMaterial

	if material != null:
		material.set_shader_parameter("stage", stage)
	else:
		print("ERROR: Camera ShaderMaterial not found")

	match stage:

		0:
			set_lens_layer(chip_small, 0.0)
			set_lens_layer(chip_big, 0.0)
			set_lens_layer(blood_1, 0.0)
			set_lens_layer(blood_2, 0.0)

		1:
			set_lens_layer(chip_small, 0.3)
			set_lens_layer(chip_big, 0.0)
			set_lens_layer(blood_1, 0.0)
			set_lens_layer(blood_2, 0.0)

		2:
			set_lens_layer(chip_small, 0.75)
			set_lens_layer(chip_big, 0.0)
			set_lens_layer(blood_1, 0.0)
			set_lens_layer(blood_2, 0.0)

		3:
			set_lens_layer(chip_small, 1.0)
			set_lens_layer(chip_big, 0.0)
			set_lens_layer(blood_1, 0.8)
			set_lens_layer(blood_2, 0.0)

		4:
			set_lens_layer(chip_small, 1.0)
			set_lens_layer(chip_big, 1.0)
			set_lens_layer(blood_1, 0.0)
			set_lens_layer(blood_2, 1.0)

	print("CAMERA DAMAGE STAGE: ", stage)


func set_lens_layer(
	layer: TextureRect,
	opacity: float
) -> void:

	if layer == null:
		print("ERROR: Lens layer not found")
		return

	layer.visible = opacity > 0.0

	var color := layer.self_modulate
	color.a = opacity
	layer.self_modulate = color

	if opacity > 0.0:

		if layer.texture == null:
			print("ERROR: Missing texture: ", layer.name)

		if not layer.is_visible_in_tree():
			print("ERROR: Hidden lens layer: ", layer.name)


# ---------- HEALTH ----------

func set_health(
	current_hp: float,
	maximum_hp: float
) -> void:

	print("HUD RECEIVED HP: ", current_hp)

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


# ---------- MISSION HUD ----------

func set_objective(text: String) -> void:
	objective_label.text = text


func set_progress(value: float) -> void:
	plant_bar.visible = value > 0.0 and value < 1.0
	plant_bar.value = value * 100.0


func show_end(text: String) -> void:

	ended = true
	end_label.text = text
	end_label.visible = true


func show_banner(
	text: String,
	seconds := 3.0
) -> void:

	if ended:
		return

	end_label.text = text
	end_label.visible = true

	await get_tree().create_timer(seconds).timeout

	if not ended:
		end_label.visible = false
